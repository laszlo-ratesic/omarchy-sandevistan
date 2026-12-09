"""Parse an Omarchy menu extension file the way the shell's MenuModel.js does
(full-line comments and trailing commas dropped), and check our entry if it
is there. Used by tests/install-sandbox.sh."""
import json
import re
import sys

text = open(sys.argv[1]).read()
text = re.sub(r"(?m)^\s*//[^\n]*(\n|$)", "", text)
text = re.sub(r",(\s*[}\]])", r"\1", text)
menu = json.loads(text)
entry = menu.get("setup.sandevistan")
assert entry is None or entry["action"].endswith("panel open"), entry
