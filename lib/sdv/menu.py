"""The Omarchy menu entry for CONTROL DECK, in the user's menu extension file.

    python3 -m sdv.menu add FILE ACTION   put the entry in (or refresh it)
    python3 -m sdv.menu remove FILE       take exactly our lines out
    python3 -m sdv.menu status FILE       print "present" or "absent"

The entry is two lines, a marker comment and one JSONC member, placed right
after the file's opening brace: the menu parser drops full-line comments and
trailing commas, so the file stays valid whatever follows. Nothing else in
the file is touched, and a file that is a symlink, isn't ours, or has no
opening-brace line is refused rather than guessed at.
"""
import json
import os
import sys

MARK = "// sandevistan (install.sh): CONTROL DECK. uninstall.sh removes this line and the next."
KEY = '"setup.sandevistan"'
NEW_FILE = "{\n  // Extend the Quickshell Omarchy menu with JSONC.\n}\n"


def entry(action: str) -> str:
    member = {"icon": "\U000f140b", "label": "Sandevistan",
              "description": "CONTROL DECK: modes, themes, effects and diagnostics", "action": action}
    return f"  {KEY}: {json.dumps(member, ensure_ascii=False)},"


def strip(lines):
    out, skip = [], False
    for line in lines:
        if skip:
            skip = False
            if line.strip().startswith(KEY):
                continue
        if line.strip() == MARK:
            skip = True
            continue
        out.append(line)
    return out


def check(path):
    if os.path.islink(path):
        raise SystemExit(f"refusing to edit {path}: it is a symlink")
    if os.path.exists(path) and (not os.path.isfile(path) or os.stat(path).st_uid != os.getuid()):
        raise SystemExit(f"refusing to edit {path}: not a plain file you own")


def write(path, text):
    # In place, so the file keeps its inode and mode.
    with open(path, "r+" if os.path.exists(path) else "w") as f:
        f.write(text)
        f.truncate()


def main(argv):
    if len(argv) < 2 or argv[0] not in ("add", "remove", "status"):
        raise SystemExit(__doc__)
    op, path = argv[0], argv[1]
    check(path)
    text = ""
    if os.path.exists(path):
        with open(path) as f:
            text = f.read()
    lines = text.split("\n")
    present = any(l.strip() == MARK for l in lines)
    if op == "status":
        print("present" if present else "absent")
        return 0
    if op == "remove":
        if present:
            rest = "\n".join(strip(lines))
            if rest.strip() == NEW_FILE.strip():
                os.remove(path)  # the file add created, and nothing else in it
            else:
                write(path, rest)
        print("removed" if present else "absent")
        return 0
    if len(argv) < 3:
        raise SystemExit("add needs FILE ACTION")
    if not text.strip():
        lines = NEW_FILE.split("\n")
    lines = strip(lines)
    try:
        i = next(n for n, l in enumerate(lines) if l.strip() == "{")
    except StopIteration:
        raise SystemExit(f"{path}: no line holding just the opening brace; add the entry by hand")
    lines[i + 1:i + 1] = ["  " + MARK, entry(argv[2])]
    write(path, "\n".join(lines))
    print("added")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
