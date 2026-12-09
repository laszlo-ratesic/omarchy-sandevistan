"""Bundled themes: collision-safe install, update and removal.

A bundled theme installed into ~/.config/omarchy/themes/<dir> carries a
manifest, <dir>/.sandevistan, recording the SHA-256 of every file we put
there. That is the whole ownership model:

* a theme directory without our manifest is the user's: never written to;
* a file whose hash still matches the manifest is ours: it may be updated
  or removed;
* a file the user changed, added, or deleted stays exactly as they left it.

If the user already has a theme with the bundled name, the bundled copy is
installed beside it as "<name>-sdv".

    python3 -m sdv.themes plan|install  SRC_THEME_DIR THEMES_DIR [VERSION]
    python3 -m sdv.themes remove        THEMES_DIR DIR_NAME

Each prints one JSON object describing what it did (or would do).
"""
import hashlib
import json
import os
import shutil
import sys

MANIFEST = ".sandevistan"
ALT_SUFFIX = "-sdv"


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def bundle_files(src):
    """Relative paths of every file in a bundled theme source dir."""
    out = []
    for root, dirs, files in os.walk(src):
        dirs.sort()
        for name in sorted(files):
            if name == MANIFEST:
                continue
            out.append(os.path.relpath(os.path.join(root, name), src))
    return out


def read_manifest(d):
    """(is_ours, bundled_id, {rel: sha}) for a theme dir.

    An empty or unreadable marker (written by early versions) still means
    "ours", but with no recorded hashes: every existing file then counts as
    modified unless it is identical to the new bundle.
    """
    p = os.path.join(d, MANIFEST)
    if not os.path.isfile(p) or os.path.islink(p):
        return False, None, {}
    try:
        with open(p) as f:
            m = json.load(f)
        return True, m.get("bundled"), dict(m.get("files") or {})
    except (OSError, ValueError, AttributeError):
        return True, None, {}


def resolve(themes, bundled_id):
    """Pick the directory the bundled theme lives in, or should go to.

    Returns (dir_name, state) with state one of:
      "new"      nothing there yet: install
      "ours"     our managed copy: update it
      "blocked"  both the name and the -sdv name are the user's own themes
    """
    for name in (bundled_id, bundled_id + ALT_SUFFIX):
        d = os.path.join(themes, name)
        if not os.path.lexists(d):
            return name, "new"
        ours, bid, _ = read_manifest(d)
        if ours and bid in (None, bundled_id) and os.path.isdir(d) and not os.path.islink(d):
            return name, "ours"
    return None, "blocked"


def plan(src, themes):
    """What install() would do, without touching anything."""
    bid = os.path.basename(os.path.normpath(src))
    name, state = resolve(themes, bid)
    res = {"theme": bid, "dir": name, "state": state, "collision": bool(name and name != bid),
           "add": [], "update": [], "keep_modified": [], "keep_deleted": [], "remove": [], "unchanged": 0}
    if state == "blocked":
        return res
    dest = os.path.join(themes, name)
    _, _, recorded = read_manifest(dest) if state == "ours" else (False, None, {})
    new = {rel: sha256(os.path.join(src, rel)) for rel in bundle_files(src)}
    for rel, want in new.items():
        p = os.path.join(dest, rel)
        if not os.path.lexists(p):
            # Something we installed before and the user deleted: respect that.
            (res["keep_deleted"] if rel in recorded else res["add"]).append(rel)
            continue
        if os.path.islink(p) or not os.path.isfile(p):
            res["keep_modified"].append(rel)
            continue
        have = sha256(p)
        if have == want:
            res["unchanged"] += 1
        elif recorded.get(rel) == have:
            res["update"].append(rel)
        else:
            res["keep_modified"].append(rel)
    for rel, old in recorded.items():
        if rel in new:
            continue
        p = os.path.join(dest, rel)
        if os.path.isfile(p) and not os.path.islink(p) and sha256(p) == old:
            res["remove"].append(rel)
    res["_new"] = new
    res["_recorded"] = recorded
    return res


def _safe_join(base, rel):
    p = os.path.normpath(os.path.join(base, rel))
    if not p.startswith(os.path.normpath(base) + os.sep):
        raise ValueError(f"path escapes theme dir: {rel}")
    return p


def install(src, themes, version=""):
    res = plan(src, themes)
    if res["state"] == "blocked":
        return _public(res)
    dest = os.path.join(themes, res["dir"])
    new, recorded = res["_new"], res["_recorded"]
    os.makedirs(dest, exist_ok=True)
    for rel in res["add"] + res["update"]:
        target = _safe_join(dest, rel)
        os.makedirs(os.path.dirname(target), exist_ok=True)
        tmp = target + ".sdv-tmp"
        shutil.copyfile(os.path.join(src, rel), tmp)
        os.replace(tmp, target)
    for rel in res["remove"]:
        os.unlink(_safe_join(dest, rel))
        _prune_dirs(dest, os.path.dirname(rel))
    files = {}
    for rel, want in new.items():
        if rel in res["keep_modified"]:
            # Keep the hash we installed (if any), so it stays "modified".
            if rel in recorded:
                files[rel] = recorded[rel]
        elif rel in res["keep_deleted"]:
            files[rel] = recorded[rel]
        else:
            files[rel] = want
    with open(os.path.join(dest, MANIFEST), "w") as f:
        json.dump({"bundled": res["theme"], "version": version, "files": files}, f, indent=1, sort_keys=True)
        f.write("\n")
    return _public(res)


def remove(themes, name):
    """Remove our unmodified files from a managed theme dir; keep the rest."""
    dest = os.path.join(themes, name)
    ours, _, recorded = read_manifest(dest)
    res = {"dir": name, "removed": [], "kept": [], "dir_removed": False, "state": "ours" if ours else "not-ours"}
    if not ours or os.path.islink(dest):
        return res
    for rel, sha in sorted(recorded.items()):
        p = _safe_join(dest, rel)
        if os.path.isfile(p) and not os.path.islink(p) and sha256(p) == sha:
            os.unlink(p)
            res["removed"].append(rel)
            _prune_dirs(dest, os.path.dirname(rel))
        elif os.path.lexists(p):
            res["kept"].append(rel)
    os.unlink(os.path.join(dest, MANIFEST))
    for root, dirs, files in os.walk(dest):
        for n in files:
            rel = os.path.relpath(os.path.join(root, n), dest)
            if rel not in res["kept"]:
                res["kept"].append(rel)
    try:
        os.rmdir(dest)
        res["dir_removed"] = True
    except OSError:
        pass
    return res


def _prune_dirs(base, rel):
    """Remove rel and its parents inside base while they are empty."""
    while rel:
        try:
            os.rmdir(os.path.join(base, rel))
        except OSError:
            return
        rel = os.path.dirname(rel)


def _public(res):
    return {k: v for k, v in res.items() if not k.startswith("_")}


def main(argv):
    if len(argv) >= 3 and argv[0] in ("plan", "install"):
        src, themes = argv[1], argv[2]
        version = argv[3] if len(argv) > 3 else ""
        out = _public(plan(src, themes)) if argv[0] == "plan" else install(src, themes, version)
    elif len(argv) == 3 and argv[0] == "remove":
        out = remove(argv[1], argv[2])
    else:
        print(__doc__, file=sys.stderr)
        return 2
    print(json.dumps(out))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
