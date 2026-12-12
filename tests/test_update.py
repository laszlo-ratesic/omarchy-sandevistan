"""sdvctl update: metadata, verification, extraction, locking, rollback.

Mocked fixtures throughout: these prove the checks refuse what they should;
they are not evidence that a real release installs (see docs/TESTING.md for
what has and hasn't been run against GitHub and a live session)."""
import fcntl
import hashlib
import io
import json
import os
import shutil
import subprocess
import sys
import tarfile
import tempfile
import unittest
import urllib.error
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "lib"))
from sdv import update as up  # noqa: E402

REL = up.RELEASES_URL
# Another test module empties PATH for the whole process; these tests need
# the system's own ssh-keygen, so they use a fixed PATH of their own.
SYSPATH = "/usr/local/bin:/usr/bin:/bin"
HAVE_SSH = shutil.which("ssh-keygen", path=SYSPATH) is not None


def release(tag, draft=False, pre=False, assets=True, **kw):
    v = tag.lstrip("v")
    r = {"tag_name": tag, "draft": draft, "prerelease": pre, "body": f"notes {v}",
         "html_url": f"{REL}/tag/{tag}", "published_at": "2026-12-12T00:00:00Z", "assets": []}
    if assets:
        for n in (f"sandevistan-{v}.tar.gz", f"sandevistan-{v}.SHA256SUMS", f"sandevistan-{v}.SHA256SUMS.sig"):
            r["assets"].append({"name": n, "browser_download_url": f"{REL}/download/{tag}/{n}", "size": 100})
    r.update(kw)
    return r


class Versions(unittest.TestCase):
    def test_semver(self):
        self.assertEqual(up.parse_version("v0.1.1"), (0, 1, 1))
        self.assertEqual(up.parse_version("0.10.2"), (0, 10, 2))
        self.assertGreater(up.parse_version("0.10.0"), up.parse_version("0.9.9"))  # numeric, not string
        for bad in ("v0.1", "v01.1.1", "v0.1.1-rc1", "v0.1.1+build", "v0.1.1 ", "latest", "", None, 5, "v1.2.3.4"):
            self.assertIsNone(up.parse_version(bad), bad)


class Metadata(unittest.TestCase):
    def test_newest_stable_wins(self):
        rs = [release("v0.1.0"), release("v0.2.0"), release("v0.1.5")]
        self.assertEqual(up.pick_latest(rs)["version"], "0.2.0")

    def test_drafts_and_prereleases_excluded(self):
        rs = [release("v0.1.1"), release("v0.3.0", draft=True), release("v0.2.0", pre=True)]
        self.assertEqual(up.pick_latest(rs)["version"], "0.1.1")

    def test_non_stable_tags_excluded(self):
        rs = [release("v0.1.1"), release("v0.2.0-rc1"), release("0.9.0"), release("nightly")]
        self.assertEqual(up.pick_latest(rs)["version"], "0.1.1")

    def test_flags_must_be_real_booleans(self):
        r = release("v0.5.0"); r["prerelease"] = "false"
        self.assertEqual(up.pick_latest([release("v0.1.1"), r])["version"], "0.1.1")
        r2 = release("v0.6.0"); del r2["draft"]
        self.assertEqual(up.pick_latest([release("v0.1.1"), r2])["version"], "0.1.1")

    def test_missing_or_foreign_assets_make_it_incomplete(self):
        self.assertFalse(up.pick_latest([release("v0.2.0", assets=False)])["complete"])
        r = release("v0.2.0")
        r["assets"][0]["browser_download_url"] = "https://evil.example/sandevistan-0.2.0.tar.gz"
        self.assertFalse(up.pick_latest([r])["complete"])
        r = release("v0.2.0")
        r["assets"][0]["size"] = up.MAX_ARCHIVE + 1
        self.assertFalse(up.pick_latest([r])["complete"])

    def test_malformed_entries_skipped_and_garbage_refused(self):
        rs = [None, 7, {"tag_name": 3}, {"tag_name": "v9.9.9", "draft": False, "prerelease": False, "assets": "x"},
              release("v0.1.1")]
        self.assertEqual(up.pick_latest(rs)["version"], "0.1.1")
        with self.assertRaises(up.UpdateError) as c:
            up.pick_latest({"message": "API rate limit exceeded"})
        self.assertEqual(c.exception.code, "bad-metadata")
        self.assertIsNone(up.pick_latest([]))

    def test_release_link_is_pinned_to_the_repo(self):
        r = release("v0.2.0", html_url="https://phish.example/x")
        self.assertEqual(up.pick_latest([r])["url"], f"{REL}/tag/v0.2.0")

    def test_notes_are_inert_text(self):
        s = up.clean_text("ok\x1b]52;c;ZXZpbA==\x07 ‮evil\nline")
        self.assertNotIn("\x1b", s); self.assertNotIn("\x07", s); self.assertNotIn("‮", s)
        self.assertIn("\n", s)
        self.assertTrue(up.clean_text("x" * 30000).endswith("…"))
        self.assertEqual(up.clean_text(None), "")


class Feed(unittest.TestCase):
    """check() against a local feed standing in for GitHub."""

    def setUp(self):
        self.d = Path(tempfile.mkdtemp())
        self.data = self.d / "data"; self.data.mkdir()
        (self.data / "VERSION").write_text("0.1.1\n")
        self.p = [mock.patch.dict(os.environ, {"SDV_UPDATE_FEED": str(self.d / "feed")}),
                  mock.patch.object(up, "DATA", self.data), mock.patch.object(up, "SIGNERS", self.data / "release-signers")]
        for p in self.p:
            p.start()
        (self.d / "feed").mkdir()

    def tearDown(self):
        for p in self.p:
            p.stop()
        shutil.rmtree(self.d)

    def feed(self, obj):
        (self.d / "feed/releases.json").write_text(obj if isinstance(obj, str) else json.dumps(obj))

    def test_no_update_when_latest_is_installed(self):
        self.feed([release("v0.1.1"), release("v0.1.0")])
        c = up.check()
        self.assertFalse(c["available"]); self.assertEqual(c["latest"], "0.1.1")

    def test_newer_release_is_available(self):
        self.feed([release("v0.1.1"), release("v0.1.2")])
        c = up.check()
        self.assertTrue(c["available"]); self.assertEqual((c["installed"], c["latest"]), ("0.1.1", "0.1.2"))

    def test_older_release_is_never_offered(self):
        self.feed([release("v0.1.0")])
        self.assertFalse(up.check()["available"])

    def test_newer_release_without_assets_is_not_available(self):
        self.feed([release("v0.2.0", assets=False)])
        c = up.check()
        self.assertFalse(c["available"]); self.assertFalse(c["complete"])

    def test_invalid_json_is_refused(self):
        self.feed("{not json")
        with self.assertRaises(up.UpdateError) as c:
            up.check()
        self.assertEqual(c.exception.code, "bad-metadata")


class Network(unittest.TestCase):
    def test_only_https_github(self):
        for bad in ("http://github.com/x", "https://github.com.evil.example/x", "https://evil.example/x",
                    "https://user:pw@github.com/x", "https://github.com:8443/x", "file:///etc/passwd", "ftp://github.com/x"):
            with self.assertRaises(up.UpdateError, msg=bad):
                up._check_url(bad)
        up._check_url("https://objects.githubusercontent.com/x")

    def test_redirect_off_github_is_refused(self):
        h = up._Redirects()
        with self.assertRaises(up.UpdateError):
            h.redirect_request(mock.Mock(), None, 302, "Found", {}, "https://evil.example/payload")
        with self.assertRaises(up.UpdateError):
            h.redirect_request(mock.Mock(), None, 302, "Found", {}, "http://objects.githubusercontent.com/x")

    def test_network_failure_is_a_clean_refusal(self):
        opener = mock.Mock()
        opener.open.side_effect = urllib.error.URLError("Name or service not known")
        with mock.patch.dict(os.environ, {}, clear=False), mock.patch("urllib.request.build_opener", return_value=opener):
            os.environ.pop("SDV_UPDATE_FEED", None)
            with self.assertRaises(up.UpdateError) as c:
                up.fetch(up.API_URL, 100)
        self.assertEqual(c.exception.code, "offline")
        self.assertIn("nothing was changed", c.exception.message)

    def test_oversized_response_is_refused(self):
        resp = mock.MagicMock()
        resp.__enter__.return_value = resp
        resp.read.side_effect = lambda n: b"x" * n
        resp.geturl.return_value = up.API_URL
        opener = mock.Mock(); opener.open.return_value = resp
        with mock.patch("urllib.request.build_opener", return_value=opener):
            os.environ.pop("SDV_UPDATE_FEED", None)
            with self.assertRaises(up.UpdateError) as c:
                up.fetch(up.API_URL, 1000)
        self.assertEqual(c.exception.code, "too-big")


class Sums(unittest.TestCase):
    H = "a" * 64

    def test_finds_the_archive(self):
        self.assertEqual(up.expected_hash(f"{self.H}  sandevistan-0.1.1.tar.gz\n".encode(), "sandevistan-0.1.1.tar.gz"), self.H)

    def test_refuses_missing_duplicate_and_odd_lines(self):
        for body in (f"{self.H}  other.tar.gz\n", f"{self.H}  a.tar.gz\n{self.H}  a.tar.gz\n",
                     f"{self.H}  a.tar.gz\n; rm -rf ~\n", f"{'A' * 64}  a.tar.gz\n", "\xff\n"):
            with self.assertRaises(up.UpdateError, msg=body):
                up.expected_hash(body.encode("latin-1"), "a.tar.gz")


def make_tar(path, entries, gz=True):
    """entries: (name, kind, data) with kind file|dir|symlink|hardlink|fifo|chr."""
    with tarfile.open(path, "w:gz" if gz else "w") as tf:
        for name, kind, data in entries:
            ti = tarfile.TarInfo(name)
            ti.mode = 0o755 if kind == "dir" else 0o644
            if kind == "file":
                ti.size = len(data); tf.addfile(ti, io.BytesIO(data)); continue
            ti.type = {"dir": tarfile.DIRTYPE, "symlink": tarfile.SYMTYPE, "hardlink": tarfile.LNKTYPE,
                       "fifo": tarfile.FIFOTYPE, "chr": tarfile.CHRTYPE}[kind]
            if kind in ("symlink", "hardlink"):
                ti.linkname = data
            tf.addfile(ti)


class Extract(unittest.TestCase):
    TOP = "sandevistan-0.1.2"

    def setUp(self):
        self.d = Path(tempfile.mkdtemp())

    def tearDown(self):
        shutil.rmtree(self.d)

    def ok_entries(self):
        return [(self.TOP, "dir", None), (f"{self.TOP}/install.sh", "file", b"#!/bin/bash\n"),
                (f"{self.TOP}/VERSION", "file", b"0.1.2\n")]

    def attempt(self, extra):
        a = self.d / "a.tar.gz"
        make_tar(a, self.ok_entries() + extra)
        with self.assertRaises(up.UpdateError) as c:
            up.safe_extract(a, self.d / "out", self.TOP)
        self.assertEqual(c.exception.code, "bad-archive")
        self.assertFalse((self.d / "out").exists(), "nothing may be written when any entry is refused")
        self.assertFalse((self.d / "pwned").exists())

    def test_clean_archive_extracts(self):
        a = self.d / "a.tar.gz"; make_tar(a, self.ok_entries())
        root = up.safe_extract(a, self.d / "out", self.TOP)
        self.assertTrue((root / "install.sh").is_file())

    def test_parent_traversal(self):
        self.attempt([(f"{self.TOP}/../../pwned", "file", b"x")])

    def test_absolute_path(self):
        self.attempt([(str(self.d / "pwned"), "file", b"x")])

    def test_symlink(self):
        self.attempt([(f"{self.TOP}/link", "symlink", "/etc/passwd")])

    def test_hardlink(self):
        self.attempt([(f"{self.TOP}/hl", "hardlink", "/etc/passwd")])

    def test_device_and_fifo(self):
        self.attempt([(f"{self.TOP}/dev", "chr", None)])
        self.attempt([(f"{self.TOP}/fifo", "fifo", None)])

    def test_second_top_folder(self):
        self.attempt([("elsewhere/x", "file", b"x")])

    def test_no_installer(self):
        a = self.d / "a.tar.gz"; make_tar(a, [(self.TOP, "dir", None), (f"{self.TOP}/VERSION", "file", b"0.1.2")])
        with self.assertRaises(up.UpdateError):
            up.safe_extract(a, self.d / "out", self.TOP)

    def test_extracts_from_the_verified_bytes(self):
        a = self.d / "a.tar.gz"; make_tar(a, self.ok_entries())
        root = up.safe_extract(a.read_bytes(), self.d / "out", self.TOP)
        self.assertTrue((root / "VERSION").is_file())

    def test_entry_count_limit_applies_while_reading(self):
        a = self.d / "a.tar.gz"
        make_tar(a, self.ok_entries() + [(f"{self.TOP}/f{i}", "file", b"") for i in range(20)])
        with mock.patch.object(up, "MAX_MEMBERS", 10):
            with self.assertRaises(up.UpdateError):
                up.safe_extract(a.read_bytes(), self.d / "out", self.TOP)
        self.assertFalse((self.d / "out").exists())

    def test_declared_size_limit(self):
        a = self.d / "a.tar.gz"
        make_tar(a, self.ok_entries() + [(f"{self.TOP}/big", "file", b"x" * 5000)])
        with mock.patch.object(up, "MAX_UNPACKED", 1000):
            with self.assertRaises(up.UpdateError):
                up.safe_extract(a.read_bytes(), self.d / "out", self.TOP)

    def test_corrupt_archive(self):
        a = self.d / "a.tar.gz"; a.write_bytes(b"\x1f\x8b\x08\x00garbage" * 20)
        with self.assertRaises(up.UpdateError) as c:
            up.safe_extract(a, self.d / "out", self.TOP)
        self.assertEqual(c.exception.code, "bad-archive")


@unittest.skipUnless(HAVE_SSH, "ssh-keygen not installed")
class Signed(unittest.TestCase):
    """A throwaway release key per test run; nothing outside a temp dir."""

    @classmethod
    def setUpClass(cls):
        cls.path = mock.patch.dict(os.environ, {"PATH": SYSPATH})
        cls.path.start()
        cls.d = Path(tempfile.mkdtemp())
        for k in ("release", "other"):
            subprocess.run(["ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-C", "test", "-f", str(cls.d / k)], check=True)
        pub = (cls.d / "release.pub").read_text().split()
        cls.signers = cls.d / "release-signers"
        cls.signers.write_text(f'# test\n{up.SIGNER} namespaces="{up.NAMESPACE}" {pub[0]} {pub[1]}\n')

    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.d)
        cls.path.stop()

    def sign(self, data: bytes, key="release", ns=up.NAMESPACE) -> bytes:
        w = Path(tempfile.mkdtemp(dir=self.d)); f = w / "msg"; f.write_bytes(data)
        subprocess.run(["ssh-keygen", "-Y", "sign", "-q", "-f", str(self.d / key), "-n", ns, str(f)],
                       check=True, stdin=subprocess.DEVNULL)
        return (w / "msg.sig").read_bytes()

    def test_good_signature(self):
        up.verify_signature(b"sums\n", self.sign(b"sums\n"), self.signers)

    def test_tampered_checksums(self):
        sig = self.sign(b"aaaa  sandevistan-0.1.2.tar.gz\n")
        with self.assertRaises(up.UpdateError) as c:
            up.verify_signature(b"bbbb  sandevistan-0.1.2.tar.gz\n", sig, self.signers)
        self.assertEqual(c.exception.code, "bad-signature")

    def test_untrusted_key(self):
        with self.assertRaises(up.UpdateError):
            up.verify_signature(b"x", self.sign(b"x", key="other"), self.signers)

    def test_wrong_namespace(self):
        with self.assertRaises(up.UpdateError):
            up.verify_signature(b"x", self.sign(b"x", ns="git"), self.signers)

    def test_garbage_signature(self):
        with self.assertRaises(up.UpdateError):
            up.verify_signature(b"x", b"-----BEGIN SSH SIGNATURE-----\nAAAA\n-----END SSH SIGNATURE-----\n", self.signers)

    def test_no_trusted_key_configured(self):
        empty = self.d / "empty"; empty.write_text("# no keys yet\n")
        with self.assertRaises(up.UpdateError) as c:
            up.verify_signature(b"x", self.sign(b"x"), empty)
        self.assertEqual(c.exception.code, "no-signer")

    def build(self, v="0.1.2", version_file=None, mutate=None, manifest=None):
        """A release in a local feed: archive, signed sums, metadata."""
        feed = self.d / f"feed-{v}-{id(mutate)}"; shutil.rmtree(feed, ignore_errors=True); feed.mkdir()
        top = f"sandevistan-{v}"
        arc = feed / f"{top}.tar.gz"
        make_tar(arc, [(top, "dir", None), (f"{top}/install.sh", "file", b"#!/bin/bash\n"),
                       (f"{top}/VERSION", "file", (version_file or v).encode() + b"\n"),
                       (f"{top}/plugin", "dir", None),
                       (f"{top}/plugin/manifest.json", "file", json.dumps({"version": manifest or v}).encode())])
        sums = f"{hashlib.sha256(arc.read_bytes()).hexdigest()}  {top}.tar.gz\n".encode()
        (feed / f"{top}.SHA256SUMS").write_bytes(sums)
        (feed / f"{top}.SHA256SUMS.sig").write_bytes(self.sign(sums))
        if mutate:
            mutate(feed, arc)
        r = release(f"v{v}")
        for a in r["assets"]:
            a["size"] = (feed / a["name"]).stat().st_size
        (feed / "releases.json").write_text(json.dumps([r]))
        return feed, up.pick_latest([r])

    def prepare(self, feed, rel):
        with mock.patch.dict(os.environ, {"SDV_UPDATE_FEED": str(feed)}), \
                mock.patch.object(up, "SIGNERS", self.signers), mock.patch.object(up, "CACHE", self.d / "cache"):
            return up.prepare(rel, say=lambda *_: None)

    def test_verified_release_prepares(self):
        work, src, sha = self.prepare(*self.build())
        self.assertEqual((src / "VERSION").read_text().strip(), "0.1.2")
        self.assertEqual(oct((self.d / "cache").stat().st_mode & 0o777), "0o700")

    def test_corrupt_download(self):
        def flip(feed, arc):
            b = bytearray(arc.read_bytes()); b[-5] ^= 0xFF; arc.write_bytes(bytes(b))
        with self.assertRaises(up.UpdateError) as c:
            self.prepare(*self.build(mutate=flip))
        self.assertEqual(c.exception.code, "bad-checksum")

    def test_truncated_download(self):
        feed, rel = self.build()
        rel["assets"]["archive"]["size"] += 10
        with self.assertRaises(up.UpdateError) as c:
            self.prepare(feed, rel)
        self.assertEqual(c.exception.code, "bad-download")

    def test_resigned_by_attacker(self):
        def resign(feed, arc):
            sums = f"{hashlib.sha256(arc.read_bytes()).hexdigest()}  {arc.name}\n".encode()
            (feed / f"{arc.name[:-7]}.SHA256SUMS").write_bytes(sums)
            (feed / f"{arc.name[:-7]}.SHA256SUMS.sig").write_bytes(self.sign(sums, key="other"))
        with self.assertRaises(up.UpdateError) as c:
            self.prepare(*self.build(mutate=resign))
        self.assertEqual(c.exception.code, "bad-signature")

    def test_version_inside_must_match(self):
        with self.assertRaises(up.UpdateError):
            self.prepare(*self.build(version_file="0.1.1"))

    def test_plugin_version_inside_must_match(self):
        with self.assertRaises(up.UpdateError):
            self.prepare(*self.build(manifest="0.1.1"))

    def test_older_signed_release_cannot_pose_as_newer(self):
        # A genuinely signed 0.1.1 archive, renamed and listed as 0.1.2: the
        # signed checksum file names 0.1.1, and the archive says 0.1.1 inside.
        old_feed, _ = self.build(v="0.1.1")
        feed = self.d / "replay"; shutil.rmtree(feed, ignore_errors=True); feed.mkdir()
        shutil.copy(old_feed / "sandevistan-0.1.1.tar.gz", feed / "sandevistan-0.1.2.tar.gz")
        shutil.copy(old_feed / "sandevistan-0.1.1.SHA256SUMS", feed / "sandevistan-0.1.2.SHA256SUMS")
        shutil.copy(old_feed / "sandevistan-0.1.1.SHA256SUMS.sig", feed / "sandevistan-0.1.2.SHA256SUMS.sig")
        r = release("v0.1.2")
        for a in r["assets"]:
            a["size"] = (feed / a["name"]).stat().st_size
        with self.assertRaises(up.UpdateError) as c:
            self.prepare(feed, up.pick_latest([r]))
        self.assertEqual(c.exception.code, "bad-sums")

    def test_signers_file_must_have_the_exact_shape(self):
        pub = (self.d / "release.pub").read_text().split()
        good = f'{up.SIGNER} namespaces="{up.NAMESPACE}" {pub[0]} {pub[1]}'
        self.assertEqual(len(up.trusted_keys(self.signers)), 1)
        self.assertTrue(up.trusted_keys(self.signers)[0].startswith("SHA256:"))
        for bad in (f"{pub[0]} {pub[1]}",                                   # no principal
                    f'{up.SIGNER} {pub[0]} {pub[1]}',                         # no namespace restriction
                    f'* namespaces="{up.NAMESPACE}" {pub[0]} {pub[1]}',      # wildcard principal
                    f'{up.SIGNER} namespaces="git" {pub[0]} {pub[1]}',       # other namespace
                    f'{up.SIGNER} cert-authority,namespaces="{up.NAMESPACE}" {pub[0]} {pub[1]}',
                    f'{up.SIGNER} namespaces="{up.NAMESPACE}" ssh-rsa AAAAB3NzaC1yc2E'):
            f = self.d / "s"; f.write_text(good + "\n" + bad + "\n")
            self.assertEqual(up.trusted_keys(f), [], bad)  # one bad line distrusts the file
            with self.assertRaises(up.UpdateError):
                up.verify_signature(b"x", self.sign(b"x"), f)

    def test_missing_asset(self):
        feed, rel = self.build()
        (feed / "sandevistan-0.1.2.SHA256SUMS.sig").unlink()
        with self.assertRaises(up.UpdateError) as c:
            self.prepare(feed, rel)
        self.assertEqual(c.exception.code, "download")


class LockAndStatus(unittest.TestCase):
    def setUp(self):
        self.d = Path(tempfile.mkdtemp())
        self.p = [mock.patch.object(up, "LOCK", self.d / "u.lock"), mock.patch.object(up, "STATUS_FILE", self.d / "update.json"),
                  mock.patch.object(up.core, "STATE_DIR", self.d)]
        for p in self.p:
            p.start()

    def tearDown(self):
        for p in self.p:
            p.stop()
        shutil.rmtree(self.d)

    def test_concurrent_update_refused(self):
        held = open(self.d / "u.lock", "w"); fcntl.flock(held, fcntl.LOCK_EX)
        try:
            with self.assertRaises(up.UpdateError) as c:
                with up.Lock():
                    pass
            self.assertEqual(c.exception.code, "busy")
        finally:
            held.close()
        with up.Lock():
            pass

    def test_interrupted_install_is_reported(self):
        p = subprocess.Popen([sys.executable, "-c", ""]); p.wait()  # a pid that is gone
        (self.d / "update.json").write_text(json.dumps({"state": "installing", "pid": p.pid, "to": "0.1.2"}))
        st = up.read_status()
        self.assertEqual(st["state"], "interrupted")
        self.assertIn("--rollback", st["message"])

    def test_running_install_is_not_called_interrupted(self):
        up.write_status(state="installing", to="0.1.2")
        self.assertEqual(up.read_status()["state"], "installing")

    def test_tampered_status_is_read_as_data(self):
        (self.d / "update.json").write_text(json.dumps({
            "state": "done", "to": "0.1.2", "message": "ok\x1b[2J", "url": "https://evil.example/x",
            "pid": True, "verified": {"sha256": 5, "signature": "x"}, "extra": "dropped"}))
        st = up.read_status()
        self.assertNotIn("url", st); self.assertNotIn("extra", st); self.assertNotIn("pid", st)
        self.assertNotIn("\x1b", st["message"])
        self.assertEqual(st["verified"], {"signature": "x"})

    def test_damaged_status_file(self):
        (self.d / "update.json").write_text("[1, 2")
        self.assertEqual(up.read_status(), {})


class Snapshot(unittest.TestCase):
    def setUp(self):
        self.d = Path(tempfile.mkdtemp())
        self.data = self.d / "share/sandevistan"; self.conf = self.d / "config"
        (self.data / "lib/sdv").mkdir(parents=True); (self.data / "backups/x").mkdir(parents=True)
        (self.data / "VERSION").write_text("0.1.1\n"); (self.data / "lib/sdv/core.py").write_text("old")
        self.plugin = self.conf / "omarchy/plugins/sandevistan.core"; self.plugin.mkdir(parents=True)
        (self.plugin / "Deck.qml").write_text("old deck")
        (self.conf / "hypr").mkdir(parents=True); (self.conf / "hypr/bindings.lua").write_text("old binds")
        self.p = [mock.patch.object(up, "DATA", self.data), mock.patch.object(up, "CONF", self.conf),
                  mock.patch.object(up, "ROLLBACK", self.data / "rollback"), mock.patch.object(up, "PLUGIN_DIR", self.plugin),
                  mock.patch.object(up, "_run", return_value=0), mock.patch.dict(os.environ, {"XDG_DATA_HOME": str(self.d / "share")}),
                  mock.patch.object(Path, "home", return_value=self.d)]
        for p in self.p:
            p.start()

    def tearDown(self):
        for p in self.p:
            p.stop()
        shutil.rmtree(self.d)

    def test_failed_install_is_undone(self):
        snap = up.take_snapshot("0.1.1")
        self.assertFalse((snap / "program/backups").exists(), "backups aren't copied into the snapshot")
        (self.data / "VERSION").write_text("0.1.2\n"); (self.data / "lib/sdv/core.py").write_text("new")
        (self.data / "lib/sdv/added.py").write_text("new file")
        (self.plugin / "Deck.qml").write_text("new deck"); (self.conf / "hypr/bindings.lua").write_text("new binds")
        up.restore_snapshot(snap, user_files=True)
        self.assertEqual(up.installed_version(), "0.1.1")
        self.assertEqual((self.data / "lib/sdv/core.py").read_text(), "old")
        self.assertFalse((self.data / "lib/sdv/added.py").exists())
        self.assertEqual((self.plugin / "Deck.qml").read_text(), "old deck")
        self.assertEqual((self.conf / "hypr/bindings.lua").read_text(), "old binds")
        self.assertTrue((self.data / "backups/x").is_dir(), "installer backups survive a rollback")

    def test_later_rollback_keeps_user_files(self):
        snap = up.take_snapshot("0.1.1")
        (self.data / "VERSION").write_text("0.1.2\n"); (self.conf / "hypr/bindings.lua").write_text("edited since")
        up.restore_snapshot(snap, user_files=False)
        self.assertEqual(up.installed_version(), "0.1.1")
        self.assertEqual((self.conf / "hypr/bindings.lua").read_text(), "edited since")

    def test_tampered_snapshot_cannot_redirect_a_restore(self):
        snap = up.take_snapshot("0.1.1")
        victim = self.d / "elsewhere.txt"; victim.write_text("untouched")
        meta = json.loads((snap / "snapshot.json").read_text())
        meta["files"] = {"bindings.lua": str(victim)}
        (snap / "snapshot.json").write_text(json.dumps(meta))
        up.restore_snapshot(snap, user_files=True)
        self.assertEqual(victim.read_text(), "untouched")
        self.assertEqual((self.conf / "hypr/bindings.lua").read_text(), "old binds")

    def test_incomplete_snapshot_is_refused(self):
        snap = up.take_snapshot("0.1.1")
        (snap / "program/VERSION").unlink()
        with self.assertRaises(up.UpdateError):
            up.restore_snapshot(snap, user_files=True)
        self.assertEqual(up.installed_version(), "0.1.1")

    def test_only_one_snapshot_kept(self):
        up.take_snapshot("0.1.0"); up.take_snapshot("0.1.1")
        self.assertEqual(sorted(p.name for p in (self.data / "rollback").iterdir()), ["0.1.1"])

    def test_symlinked_user_file_stays_a_link(self):
        real = self.d / "dotfiles-bindings.lua"; real.write_text("old binds")
        (self.conf / "hypr/bindings.lua").unlink(); (self.conf / "hypr/bindings.lua").symlink_to(real)
        snap = up.take_snapshot("0.1.1")
        real.write_text("new")
        up.restore_snapshot(snap, user_files=True)
        self.assertTrue((self.conf / "hypr/bindings.lua").is_symlink())
        self.assertEqual(real.read_text(), "old binds")


class Components(unittest.TestCase):
    def test_disagreement_is_reported(self):
        d = Path(tempfile.mkdtemp())
        try:
            (d / "VERSION").write_text("0.1.1\n"); (d / "install.json").write_text('{"version": "0.1.1"}')
            plug = d / "plugin"; plug.mkdir(); (plug / "manifest.json").write_text('{"version": "0.1.0"}')
            with mock.patch.object(up, "DATA", d), mock.patch.object(up, "PLUGIN_DIR", plug), mock.patch.object(up.core, "VERSION", "0.1.1"):
                c = up.components()
                self.assertFalse(c["consistent"])
                (plug / "manifest.json").write_text('{"version": "0.1.1"}')
                self.assertTrue(up.components()["consistent"])
        finally:
            shutil.rmtree(d)


if __name__ == "__main__":
    unittest.main()
