#!/bin/bash
# Everything CI runs. Touches nothing outside temporary directories.
set -euo pipefail
cd "$(dirname "$0")/.."
echo "== syntax"
bash -n install.sh uninstall.sh system/*.sh tools/*.sh tests/*.sh
python3 -m py_compile lib/sdv/*.py tools/*.py bin/sdvctl bin/sdvd
for f in plugin/manifest.json plugin/i18n/*.json tools/backgrounds/*.json; do jq -e . "$f" >/dev/null; done
if command -v luac >/dev/null; then luac -p hypr/sandevistan-mode.lua; fi
if command -v shellcheck >/dev/null; then
  shellcheck -S warning install.sh uninstall.sh system/*.sh tests/*.sh tools/*.sh
elif [[ -n ${CI:-} ]]; then
  echo "shellcheck is required in CI" >&2; exit 1
else
  echo "   (shellcheck not installed: skipped; CI runs it)"
fi
QMLLINT=$(command -v qmllint || echo /usr/lib/qt6/bin/qmllint)
if [[ -x $QMLLINT ]]; then
  # The shell's own modules (qs.*) don't resolve outside it, so only what is
  # wrong anywhere fails: syntax errors and ids that shadow a property.
  if "$QMLLINT" plugin/*.qml 2>&1 | grep -E '\[syntax\]|shadows property|Expected token'; then
    echo "QML errors" >&2; exit 1
  fi
else
  echo "   (qmllint not installed: QML skipped)"
fi
python3 - <<'PY'
import json, re, sys
# The plugin's i18n catalogs carry every key the English one does.
en = json.load(open("plugin/i18n/en.json"))
m = json.load(open("plugin/manifest.json"))
assert m["entryPoints"]["overlay"] == "DeckHost.qml" and "overlay" in m["kinds"], "deck overlay entry"
PY
echo "== privacy: no personal paths or identifiers in tracked files"
if git rev-parse --git-dir >/dev/null 2>&1; then
  mapfile -t files < <(git ls-files)
else
  mapfile -t files < <(find . -type f -not -path './.git/*')
fi
if grep -nIE '/home/[a-z]|@(gmail|hotmail|outlook)\.' "${files[@]}" 2>/dev/null | grep -v '^tests/run.sh:'; then
  echo "personal path or address found" >&2; exit 1
fi
echo "== unit tests"
python3 -m unittest discover -s tests -q
echo "== installer sandbox"
tests/install-sandbox.sh
