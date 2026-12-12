#!/bin/bash
# Is the installed SANDEVISTAN exactly COMMIT? For acceptance testing, which
# must name the commit it ran on (AGENTS.md): every installed program and
# plugin file is compared with that commit's tree. Reads only.
#
#   tools/check-install.sh COMMIT       e.g. tools/check-install.sh HEAD
set -euo pipefail
[[ $# -eq 1 ]] || { echo "usage: tools/check-install.sh COMMIT" >&2; exit 2; }
repo=$(cd "$(dirname "$0")/.." && pwd) commit=$1
git -C "$repo" rev-parse -q --verify "$commit^{commit}" >/dev/null || { echo "check-install: no commit $commit" >&2; exit 2; }
DATA=${XDG_DATA_HOME:-$HOME/.local/share}/sandevistan
PLUG=${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/plugins/sandevistan.core
T=$(mktemp -d)
trap '[[ -n $T && -d $T ]] && rm -rf -- "$T"' EXIT
git -C "$repo" archive "$commit" | tar -x -C "$T"
bad=0; n=0
cmpf() { n=$((n+1)); if ! cmp -s "$1" "$2"; then echo "DIFFERS  $2"; bad=$((bad+1)); fi; }
tree() { # src-dir installed-dir
  local f
  while IFS= read -r f; do cmpf "$1/$f" "$2/$f"; done < <(cd "$1" && find . -type f -not -path '*/__pycache__/*' | sort)
  while IFS= read -r f; do [[ -e $1/$f ]] || { echo "EXTRA    $2/$f"; bad=$((bad+1)); }; done < <(cd "$2" && find . -type f -not -path '*/__pycache__/*' | sort)
}
tree "$T/lib" "$DATA/lib"; tree "$T/system" "$DATA/system"; tree "$T/plugin" "$DATA/plugin"; tree "$T/plugin" "$PLUG"
cmpf "$T/bin/sdvctl" "$DATA/sdvctl"; cmpf "$T/bin/sdvd" "$DATA/sdvd"; cmpf "$T/uninstall.sh" "$DATA/uninstall.sh"
[[ -f $T/share/release-signers ]] && cmpf "$T/share/release-signers" "$DATA/release-signers"
cmpf "$T/VERSION" "$DATA/VERSION"; cmpf "$T/lib/sdv/themes.py" "$DATA/uninstall-themes.py"; cmpf "$T/lib/sdv/menu.py" "$DATA/uninstall-menu.py"
echo "installed vs $(git -C "$repo" rev-parse "$commit^{commit}"): $n files compared, $bad differ"
[[ $bad -eq 0 ]]
