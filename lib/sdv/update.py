"""Updates: find, verify and install published releases (sdvctl update).

Only what a person asks for happens: nothing here runs on a timer, in the
background on its own, or as root, and nothing is sent anywhere but GitHub's
release API and download hosts (no telemetry).

Trust model (docs/UPDATING.md has the long form):
  * A release is installable only if its checksum file is signed by a release
    key listed in the `release-signers` file of the version already
    installed. The checksum file fetched next to the archive is not trusted on
    its own: anyone who can change one asset can change both. GitHub is the
    transport, the signature is the authority.
  * HTTPS only, to GitHub's API and download hosts only, redirects included.
  * Stable releases only: tags exactly vMAJOR.MINOR.PATCH, not drafts, not
    prereleases, and only newer than what is installed (no downgrades).
  * The archive is checked file by file before anything is extracted: no
    absolute paths, no "..", no links or devices, one top folder.
  * Release notes are shown as text and never interpreted.
  * Nothing downloaded runs until it has been verified and you have said yes.
  * Before installing, the current program is copied aside; if the install or
    the checks after it fail, that copy is put back.

The program keeps working without any of this: nothing else imports it.
"""
from __future__ import annotations

import base64
import fcntl
import hashlib
import io
import json
import os
import re
import shutil
import ssl
import subprocess
import tarfile
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

from . import core

REPO = "laszlo-ratesic/omarchy-sandevistan"
API_URL = f"https://api.github.com/repos/{REPO}/releases?per_page=30"
RELEASES_URL = f"https://github.com/{REPO}/releases"
ALLOWED_HOSTS = {"api.github.com", "github.com", "objects.githubusercontent.com",
                 "release-assets.githubusercontent.com"}
NAMESPACE = "sandevistan-release"      # ssh-keygen -Y sign -n
SIGNER = "sandevistan-release"         # principal in release-signers

MAX_META = 4 << 20
MAX_ARCHIVE = 128 << 20
MAX_SMALL = 64 << 10
MAX_NOTES = 20000
MAX_MEMBERS = 5000

DATA = Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local/share") / "sandevistan"
CONF = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config")
CACHE = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "sandevistan" / "update"
SIGNERS = DATA / "release-signers"
ROLLBACK = DATA / "rollback"
STATUS_FILE = core.STATE_DIR / "update.json"
LOG = core.STATE_DIR / "update.log"
LOCK = core.RUNTIME_DIR / "sandevistan-update.lock"
PLUGIN_DIR = CONF / "omarchy/plugins" / core.PLUGIN_ID

SEMVER = re.compile(r"^v(0|[1-9][0-9]{0,4})\.(0|[1-9][0-9]{0,4})\.(0|[1-9][0-9]{0,4})$")
HEX64 = re.compile(r"^[0-9a-f]{64}$")


class UpdateError(Exception):
    """A refusal or failure with a short code the deck can show."""

    def __init__(self, code: str, message: str):
        super().__init__(message)
        self.code = code
        self.message = message


# ---------------------------------------------------------------------------
# versions

def parse_version(s) -> tuple | None:
    if not isinstance(s, str):
        return None
    m = SEMVER.match(s if s.startswith("v") else "v" + s)
    return tuple(int(x) for x in m.groups()) if m else None


def _read(path: Path) -> str | None:
    try:
        return path.read_text().strip()
    except OSError:
        return None


def installed_version() -> str | None:
    return _read(DATA / "VERSION")


def components() -> dict:
    """What each installed piece says its version is. They agree after a good
    install; `sdvctl version` and the deck show them, the updater checks them."""
    plugin = None
    try:
        plugin = json.loads((PLUGIN_DIR / "manifest.json").read_text()).get("version")
    except (OSError, ValueError, AttributeError):
        pass
    rec = None
    try:
        rec = json.loads((DATA / "install.json").read_text()).get("version")
    except (OSError, ValueError, AttributeError):
        pass
    c = {"program": installed_version(), "cli": core.VERSION, "plugin": plugin, "record": rec}
    present = [v for v in c.values() if v]
    c["consistent"] = bool(present) and len(set(present)) == 1 and len(present) == len(c)
    return c


# ---------------------------------------------------------------------------
# status file: how the deck (and a later sdvctl) learns what an update did

STATUS_FIELDS = {"state": str, "from": str, "to": str, "message": str, "url": str, "log": str, "code": str,
                 "snapshot": str, "pid": int, "updated": (int, float), "finished": (int, float),
                 "checked_versions": bool, "verified": dict}


def read_status() -> dict:
    """The last update's record. The file is the user's own, so it is read as
    data: unknown keys and wrong types are dropped, text is made inert."""
    try:
        raw = json.loads(STATUS_FILE.read_text())
    except (OSError, ValueError):
        return {}
    if not isinstance(raw, dict):
        return {}
    st = {}
    for k, t in STATUS_FIELDS.items():
        v = raw.get(k)
        if isinstance(v, t) and not (t is int and isinstance(v, bool)):
            st[k] = clean_text(v, 600) if isinstance(v, str) else v
    if isinstance(st.get("verified"), dict):
        ver = st["verified"]
        st["verified"] = {k: clean_text(ver[k], 100) for k in ("signature", "sha256") if isinstance(ver.get(k), str)}
    if "url" in st and not re.fullmatch(re.escape(RELEASES_URL) + r"/tag/v\d+\.\d+\.\d+", st["url"]):
        del st["url"]
    if st.get("state") in ("downloading", "verifying", "installing", "checking-install", "rolling-back", "reverting"):
        pid = st.get("pid")
        alive = isinstance(pid, int) and pid > 0 and Path(f"/proc/{pid}").exists()
        if not alive:
            st["state"] = "interrupted"
            st["message"] = (f"the update to {st.get('to')} stopped before it finished. "
                             "Run sdvctl update to try again, or sdvctl update --rollback to go back.")
    return st


def write_status(**kw) -> dict:
    st = {"pid": os.getpid(), "updated": time.time(), **kw}
    core.STATE_DIR.mkdir(parents=True, exist_ok=True)
    tmp = STATUS_FILE.with_suffix(".tmp")
    tmp.write_text(json.dumps(st, indent=1))
    os.replace(tmp, STATUS_FILE)
    return st


class Lock:
    """One update at a time. Never waits: a second update is refused."""

    def __enter__(self):
        LOCK.parent.mkdir(parents=True, exist_ok=True)
        self.fd = open(LOCK, "w")
        try:
            fcntl.flock(self.fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            self.fd.close()
            raise UpdateError("busy", "another update is already running")
        return self

    def __exit__(self, *exc):
        fcntl.flock(self.fd, fcntl.LOCK_UN)
        self.fd.close()


# ---------------------------------------------------------------------------
# network: HTTPS to GitHub only, size-capped

class _Redirects(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        _check_url(newurl)
        return super().redirect_request(req, fp, code, msg, headers, newurl)


def _check_url(url: str) -> None:
    u = urllib.parse.urlsplit(url)
    if u.scheme != "https" or u.hostname not in ALLOWED_HOSTS or u.username or u.password or (u.port not in (None, 443)):
        raise UpdateError("bad-url", f"refusing to download from {u.scheme}://{u.hostname}: only GitHub over HTTPS")


def _feed() -> Path | None:
    """SDV_UPDATE_FEED: a local folder standing in for GitHub (releases.json and
    the assets), for tests and offline mirrors. It changes where bytes come
    from, never how they are verified."""
    f = os.environ.get("SDV_UPDATE_FEED")
    return Path(f) if f else None


def fetch(url: str, limit: int, accept: str = "application/octet-stream") -> bytes:
    feed = _feed()
    if feed is not None:
        name = "releases.json" if url == API_URL else urllib.parse.urlsplit(url).path.rsplit("/", 1)[-1]
        p = feed / name
        if not p.is_file():
            raise UpdateError("download", f"{name}: not found")
        if p.stat().st_size > limit:
            raise UpdateError("too-big", f"{name} is larger than {limit >> 20} MiB")
        return p.read_bytes()
    _check_url(url)
    ctx = ssl.create_default_context()
    opener = urllib.request.build_opener(urllib.request.HTTPSHandler(context=ctx), _Redirects())
    req = urllib.request.Request(url, headers={"Accept": accept, "User-Agent": "sandevistan-updater"})
    try:
        with opener.open(req, timeout=30) as r:
            _check_url(r.geturl())
            data = r.read(limit + 1)
    except UpdateError:
        raise
    except urllib.error.HTTPError as e:
        raise UpdateError("download", f"GitHub answered {e.code} for {urllib.parse.urlsplit(url).path}")
    except (urllib.error.URLError, OSError, ssl.SSLError) as e:
        reason = getattr(e, "reason", e)
        raise UpdateError("offline", f"couldn't reach GitHub ({reason}); nothing was changed")
    if len(data) > limit:
        raise UpdateError("too-big", f"{urllib.parse.urlsplit(url).path} is larger than expected; refused")
    return data


# ---------------------------------------------------------------------------
# release metadata

def _asset_names(v: str) -> dict:
    return {"archive": f"sandevistan-{v}.tar.gz", "sums": f"sandevistan-{v}.SHA256SUMS",
            "sig": f"sandevistan-{v}.SHA256SUMS.sig"}


def clean_text(s, limit: int = MAX_NOTES) -> str:
    """Release notes as inert text: control and bidi characters dropped."""
    if not isinstance(s, str):
        return ""
    s = s.replace("\r\n", "\n")
    s = re.sub(r"[\x00-\x08\x0b-\x1f\x7f‪-‮⁦-⁩‎‏]", "", s)
    return s[:limit] + ("\n…" if len(s) > limit else "")


def pick_latest(releases) -> dict | None:
    """The newest stable release that carries everything an update needs.
    Anything malformed is skipped, not trusted halfway."""
    if not isinstance(releases, list):
        msg = releases.get("message") if isinstance(releases, dict) else None
        raise UpdateError("bad-metadata", "GitHub didn't return a release list"
                          + (f" ({clean_text(msg, 120)})" if isinstance(msg, str) else "") + "; nothing was changed")
    best = None
    for r in releases:
        if not isinstance(r, dict) or r.get("draft") is not False or r.get("prerelease") is not False:
            continue
        tag = r.get("tag_name")
        ver = parse_version(tag) if isinstance(tag, str) and tag.startswith("v") else None
        if not ver:
            continue
        v = "%d.%d.%d" % ver
        assets = r.get("assets")
        if not isinstance(assets, list):
            continue
        need = _asset_names(v)
        found = {}
        for a in assets:
            if not isinstance(a, dict) or not isinstance(a.get("name"), str):
                continue
            for k, n in need.items():
                url = a.get("browser_download_url")
                if a["name"] == n and isinstance(url, str) and url == f"{RELEASES_URL}/download/{tag}/{n}" \
                        and isinstance(a.get("size"), int) and 0 < a["size"] <= MAX_ARCHIVE:
                    found[k] = {"name": n, "url": url, "size": a["size"]}
        html = r.get("html_url")
        cand = {
            "version": v, "tag": tag, "key": ver,
            "notes": clean_text(r.get("body")),
            "url": html if isinstance(html, str) and html == f"{RELEASES_URL}/tag/{tag}" else f"{RELEASES_URL}/tag/{tag}",
            "published": r.get("published_at") if isinstance(r.get("published_at"), str) else "",
            "assets": found, "complete": len(found) == len(need),
        }
        if best is None or ver > best["key"]:
            best = cand
    return best


def check() -> dict:
    """What is installed, what is published, and whether it can be installed."""
    cur = installed_version()
    try:
        meta = json.loads(fetch(API_URL, MAX_META, "application/vnd.github+json"))
    except ValueError:
        raise UpdateError("bad-metadata", "GitHub's release list wasn't valid JSON")
    latest = pick_latest(meta)
    keys = trusted_keys()
    out = {"installed": cur, "latest": None, "available": False, "releases": RELEASES_URL,
           "signer": bool(keys), "keys": keys, "checked": time.time()}
    if latest:
        out.update(latest=latest["version"], notes=latest["notes"], url=latest["url"],
                   published=latest["published"], complete=latest["complete"])
        cur_key = parse_version(cur) if cur else None
        out["available"] = bool(latest["complete"] and (cur_key is None or latest["key"] > cur_key))
        out["_release"] = latest
    return out


# ---------------------------------------------------------------------------
# verification

SIGNER_LINE = re.compile(r'^' + re.escape(SIGNER) + r' namespaces="' + re.escape(NAMESPACE)
                         + r'" (ssh-ed25519) ([A-Za-z0-9+/]{68})(?: [^\n]*)?$')


def trusted_keys(path: Path = None) -> list[str]:
    """The release keys in release-signers, as SHA256 fingerprints. Only lines of
    exactly the expected shape count: this principal, restricted to this
    namespace, Ed25519. Anything else in the file makes it untrusted as a whole,
    so a malformed edit can't widen what is accepted."""
    path = path or SIGNERS
    try:
        lines = path.read_text().splitlines()
    except OSError:
        return []
    keys = []
    for line in lines:
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        m = SIGNER_LINE.match(line.strip())
        if not m:
            return []
        try:
            blob = base64.b64decode(m.group(2), validate=True)
        except ValueError:
            return []
        keys.append("SHA256:" + base64.b64encode(hashlib.sha256(blob).digest()).decode().rstrip("="))
    return keys


def signer_configured() -> bool:
    return bool(trusted_keys())


def verify_signature(sums: bytes, sig: bytes, signers: Path = None) -> None:
    signers = signers or SIGNERS
    if not trusted_keys(signers):
        raise UpdateError("no-signer", "this install has no valid release key to check updates against; "
                          "update once by hand (README, Updating) to get one")
    if not shutil.which("ssh-keygen"):
        raise UpdateError("no-verifier", "ssh-keygen (openssh) is needed to verify the release signature")
    with tempfile.TemporaryDirectory() as td:
        sp = Path(td) / "sums.sig"
        sp.write_bytes(sig)
        r = subprocess.run(["ssh-keygen", "-Y", "verify", "-f", str(signers), "-I", SIGNER,
                            "-n", NAMESPACE, "-s", str(sp)], input=sums, capture_output=True, timeout=30)
    if r.returncode != 0:
        raise UpdateError("bad-signature", "the release's signature doesn't match a trusted release key; refused")


def expected_hash(sums: bytes, name: str) -> str:
    try:
        text = sums.decode("ascii")
    except UnicodeDecodeError:
        raise UpdateError("bad-sums", "the checksum file isn't plain text")
    hit = None
    for line in text.splitlines():
        if not line.strip():
            continue
        m = re.fullmatch(r"([0-9a-f]{64}) [ *]([A-Za-z0-9._-]+)", line.strip())
        if not m:
            raise UpdateError("bad-sums", "the checksum file has a line it doesn't expect")
        if m.group(2) == name:
            if hit:
                raise UpdateError("bad-sums", f"{name} is listed twice")
            hit = m.group(1)
    if not hit:
        raise UpdateError("bad-sums", f"{name} isn't in the signed checksum file")
    return hit


MAX_UNPACKED = 4 * MAX_ARCHIVE


def safe_extract(archive, dest: Path, top: str) -> Path:
    """Extract only plain files and folders under `top`/, after checking every
    entry first. Nothing is written if any entry is suspicious. `archive` is
    the verified bytes themselves (or a path, in tests), so what is extracted
    is exactly what was hashed. Limits are enforced while reading the index,
    so a crafted archive can't make it decompress without bound first."""
    try:
        tf = tarfile.open(fileobj=io.BytesIO(archive), mode="r:gz") if isinstance(archive, bytes) \
            else tarfile.open(archive, "r:gz")
    except (tarfile.TarError, OSError, EOFError):
        raise UpdateError("bad-archive", "the archive can't be read")
    with tf:
        members, total = [], 0
        try:
            while True:
                m = tf.next()
                if m is None:
                    break
                n = m.name
                parts = n.split("/")
                if (n.startswith("/") or "\\" in n or "\x00" in n or ".." in parts
                        or parts[0] != top or not (m.isfile() or m.isdir())):
                    raise UpdateError("bad-archive", f"unsafe entry in the archive: {n!r}; refused")
                total += m.size
                members.append(m)
                if len(members) > MAX_MEMBERS or total > MAX_UNPACKED:
                    raise UpdateError("bad-archive", "the archive is larger than any release; refused")
        except (tarfile.TarError, OSError, EOFError):
            raise UpdateError("bad-archive", "the archive is damaged")
        if not members:
            raise UpdateError("bad-archive", "the archive is empty")
        dest.mkdir(parents=True, exist_ok=True)
        if hasattr(tarfile, "data_filter"):
            tf.extractall(dest, members=members, filter="data")
        else:  # Python < 3.11.4: the checks above already allow only plain files and folders
            tf.extractall(dest, members=members)
    root = dest / top
    if not (root / "install.sh").is_file():
        raise UpdateError("bad-archive", "the archive has no installer")
    return root


# ---------------------------------------------------------------------------
# rollback snapshot

def _snapshot_items() -> list[tuple[Path, str]]:
    """What the installer replaces wholesale (program, plugin, look module,
    service unit, launcher entry), and the user files it edits in marked
    blocks. Themes are not included: the installer never overwrites a theme
    file you changed, and the old version's themes are kept by it."""
    hypr = CONF / "hypr"
    apps = Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local/share") / "applications"
    return [
        (PLUGIN_DIR, "plugin"),
        (hypr / "sandevistan-mode.lua", "hypr-mode.lua"),
        (hypr / "hyprland.lua", "hyprland.lua"),
        (hypr / "bindings.lua", "bindings.lua"),
        (CONF / "omarchy/shell.json", "shell.json"),
        (CONF / "omarchy/extensions/omarchy-menu.jsonc", "omarchy-menu.jsonc"),
        (CONF / "systemd/user/sandevistan.service", "sandevistan.service"),
        (apps / "sandevistan-control-deck.desktop", "deck.desktop"),
    ]


PROGRAM_SKIP = {"backups", "rollback"}


def take_snapshot(version: str) -> Path:
    snap = ROLLBACK / (version or "unknown")
    tmp = ROLLBACK / ".new"
    shutil.rmtree(tmp, ignore_errors=True)
    (tmp / "program").mkdir(parents=True)
    for item in DATA.iterdir():
        if item.name in PROGRAM_SKIP or item.name.startswith("."):
            continue
        dst = tmp / "program" / item.name
        if item.is_dir() and not item.is_symlink():
            shutil.copytree(item, dst, symlinks=True)
        else:
            shutil.copy2(item, dst, follow_symlinks=False)
    have = {}
    for src, name in _snapshot_items():
        if src.is_dir() and not src.is_symlink():
            shutil.copytree(src, tmp / name, symlinks=True)
            have[name] = str(src)
        elif src.is_file():
            # Edited files may be symlinks into a dotfiles repo: keep the content.
            shutil.copy2(src, tmp / name)
            have[name] = str(src)
    (tmp / "snapshot.json").write_text(json.dumps({"version": version, "taken": time.time(), "files": sorted(have)}, indent=1))
    # Only one snapshot is kept: the version before the latest update. The new
    # one is in place before the old one goes, so there is always one.
    old = ROLLBACK / ".old"
    if snap.exists():
        os.replace(snap, old)
    os.replace(tmp, snap)
    for p in ROLLBACK.iterdir():
        if p != snap:
            shutil.rmtree(p, ignore_errors=True)
    return snap


def latest_snapshot() -> Path | None:
    if not ROLLBACK.is_dir():
        return None
    snaps = [p for p in ROLLBACK.iterdir() if (p / "snapshot.json").is_file()]
    return max(snaps, key=lambda p: p.stat().st_mtime) if snaps else None


def restore_snapshot(snap: Path, user_files: bool) -> None:
    """Put the snapshot's program back. With user_files, also the edited user
    files (right after a failed install, when they can't have changed since);
    a later --rollback leaves them, since the marked blocks still work."""
    prog = snap / "program"
    if not prog.is_dir() or not (prog / "VERSION").is_file():
        raise UpdateError("bad-snapshot", f"the saved version in {snap} is incomplete; nothing was restored")
    for item in prog.iterdir():
        dst = DATA / item.name
        if dst.is_dir() and not dst.is_symlink():
            shutil.rmtree(dst)
        elif dst.exists() or dst.is_symlink():
            dst.unlink()
        if item.is_dir() and not item.is_symlink():
            shutil.copytree(item, dst, symlinks=True)
        else:
            shutil.copy2(item, dst, follow_symlinks=False)
    replaced_wholesale = {"plugin", "hypr-mode.lua", "sandevistan.service", "deck.desktop"}
    # Targets come from this code, never from snapshot.json: a tampered
    # snapshot can't direct a restore anywhere else.
    for target, name in _snapshot_items():
        if name not in replaced_wholesale and not user_files:
            continue
        src, dst = snap / name, target
        if src.is_dir():
            stage = dst.parent / f".{dst.name}.rollback"
            shutil.rmtree(stage, ignore_errors=True)
            shutil.copytree(src, stage, symlinks=True)
            shutil.rmtree(dst, ignore_errors=True)
            os.replace(stage, dst)
        elif src.is_file():
            dst.parent.mkdir(parents=True, exist_ok=True)
            with open(src, "rb") as a, open(dst, "wb") as b:  # keeps a symlinked file's link
                shutil.copyfileobj(a, b)
    bindir = Path.home() / ".local/bin"
    for cmd in ("sdvctl", "sdvd"):
        if (DATA / cmd).exists():
            link = bindir / cmd
            if not link.exists():
                bindir.mkdir(parents=True, exist_ok=True)
                link.symlink_to(DATA / cmd)
    _run(["systemctl", "--user", "daemon-reload"])
    _run(["systemctl", "--user", "restart", "sandevistan.service"])


def _run(cmd, timeout=30) -> int:
    try:
        return subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=timeout).returncode
    except (OSError, subprocess.TimeoutExpired):
        return 1


# ---------------------------------------------------------------------------
# the update

def prepare(rel: dict, say=print, phase=lambda p: None) -> tuple[Path, Path, str]:
    """Download and verify; returns (work dir, extracted source, sha256)."""
    v = rel["version"]
    names = _asset_names(v)
    if not rel.get("complete"):
        raise UpdateError("missing-assets", f"release {v} doesn't have an installable archive with a signed checksum")
    CACHE.mkdir(parents=True, exist_ok=True)
    os.chmod(CACHE, 0o700)
    work = Path(tempfile.mkdtemp(prefix=f"{v}.", dir=CACHE))
    phase("downloading")
    say(f"downloading {names['archive']} ({rel['assets']['archive']['size'] / 1048576:.1f} MiB)")
    sums = fetch(rel["assets"]["sums"]["url"], MAX_SMALL)
    sig = fetch(rel["assets"]["sig"]["url"], MAX_SMALL)
    archive = fetch(rel["assets"]["archive"]["url"], MAX_ARCHIVE)
    if len(archive) != rel["assets"]["archive"]["size"]:
        raise UpdateError("bad-download", "the download is a different size than GitHub listed; refused")
    phase("verifying")
    say("verifying the release signature")
    verify_signature(sums, sig)
    want = expected_hash(sums, names["archive"])
    got = hashlib.sha256(archive).hexdigest()
    if got != want:
        raise UpdateError("bad-checksum", "the archive doesn't match its signed checksum; refused")
    src = safe_extract(archive, work / "src", f"sandevistan-{v}")
    try:
        manifest_v = json.loads((src / "plugin/manifest.json").read_text()).get("version")
    except (OSError, ValueError, AttributeError):
        manifest_v = None
    if _read(src / "VERSION") != v or manifest_v != v:
        raise UpdateError("bad-archive", f"the signed archive is not version {v} inside; refused")
    say(f"verified: signed by the release key, sha256 {got[:16]}…")
    return work, src, got


def installer_plan(src: Path) -> str:
    """The verified installer's own --dry-run: what it will change, in its words."""
    r = subprocess.run(["bash", str(src / "install.sh"), "--dry-run"], cwd=src, capture_output=True,
                       text=True, timeout=120, env={**os.environ, "NO_COLOR": "1"})
    return re.sub(r"\x1b\[[0-9;]*m", "", r.stdout + r.stderr)


def run_install(src: Path, frm: str, to: str, say=print, deck_was_up: bool = False, extra: dict = None) -> dict:
    """Snapshot, install, check; on any failure put the snapshot back."""
    extra = extra or {}
    write_status(state="installing", **{"from": frm}, to=to, **extra, message="saving the current version for rollback")
    try:
        snap = take_snapshot(frm)
    except OSError as e:
        write_status(state="failed", **{"from": frm}, to=to, **extra, finished=time.time(),
                     message=f"couldn't save {frm} for rollback ({e.strerror}); nothing was changed")
        raise UpdateError("snapshot", f"couldn't save {frm} for rollback ({e.strerror}); nothing was changed")
    say(f"saved {frm} for rollback ({snap})")
    write_status(state="installing", **{"from": frm}, to=to, **extra, snapshot=str(snap), message="running the installer")
    LOG.parent.mkdir(parents=True, exist_ok=True)
    say(f"installing {to} (log: {LOG})")
    try:
        with core.Lock(wait=30), open(LOG, "w") as log:
            # A mode switch never runs in the middle of the install; the
            # installer's own sdvctl calls know the lock is held for them.
            r = subprocess.run(["bash", str(src / "install.sh"), "--yes"], cwd=src, stdout=log,
                               stderr=subprocess.STDOUT, timeout=600,
                               env={**os.environ, "SDV_SWITCH_LOCK_HELD": "1", "NO_COLOR": "1"})
            rc = r.returncode
    except core.Busy:
        raise UpdateError("busy", "a mode transition didn't finish; nothing was changed. Try again.")
    except subprocess.TimeoutExpired:
        rc = 124
    problem = None if rc == 0 else f"the installer stopped with exit code {rc}"
    if problem is None:
        write_status(state="checking-install", **{"from": frm}, to=to, **extra, snapshot=str(snap), message="checking the installed version")
        problem = verify_installed(to, deck_was_up)
    if problem is None:
        return write_status(state="done", **{"from": frm}, to=to, **extra, snapshot=str(snap), log=str(LOG), checked_versions=True,
                            message=f"updated to {to}", finished=time.time())
    say(f"update failed: {problem}; putting {frm} back")
    write_status(state="rolling-back", **{"from": frm}, to=to, **extra, snapshot=str(snap), message=problem)
    try:
        restore_snapshot(snap, user_files=True)
        if PLUGIN_DIR.exists():
            _run(["omarchy-restart-shell"], timeout=20)
        back = installed_version()
        ok = back == frm
    except Exception as e:  # noqa: BLE001 - the report matters more than the type
        ok, back = False, f"error: {e}"
    st = write_status(state="rolled-back" if ok else "failed", **{"from": frm}, to=to, **extra, snapshot=str(snap), log=str(LOG),
                      message=(f"{problem}. {frm} was put back and works as before." if ok else
                               f"{problem}. Putting {frm} back also failed ({back}); see {LOG} and README, Updating."),
                      finished=time.time())
    return st


def verify_installed(to: str, deck_was_up: bool) -> str | None:
    """Ask the freshly installed program, in a new process, what it is."""
    sdvctl = Path.home() / ".local/bin/sdvctl"
    try:
        r = subprocess.run([str(sdvctl), "version", "--json"], capture_output=True, text=True, timeout=30)
        got = json.loads(r.stdout)
    except (OSError, ValueError, subprocess.TimeoutExpired):
        return "the installed sdvctl doesn't run"
    comp = got.get("components", {}) if isinstance(got, dict) else {}
    wrong = [k for k in ("program", "cli", "plugin", "record") if comp.get(k) != to]
    if wrong:
        return "installed versions disagree: " + ", ".join(f"{k} {comp.get(k)}" for k in wrong)
    if _run(["systemctl", "--user", "is-active", "--quiet", "sandevistan.service"]) != 0:
        return "the sandevistan service didn't start"
    if deck_was_up:
        # The installer restarts the shell when the plugin changed; give the new
        # shell time to come up before deciding CONTROL DECK is missing.
        for _ in range(40):
            if core.deck_available():
                break
            time.sleep(0.5)
        else:
            return "CONTROL DECK didn't come back after the shell restarted"
    return None
