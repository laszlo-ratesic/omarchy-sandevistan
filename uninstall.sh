#!/bin/bash
# SANDEVISTAN / STEALTH uninstaller.
#
#   uninstall.sh           remove the program, plugin, daemon, Hyprland blocks and shortcuts;
#                          switches to your AC mode first (your own theme); keeps your config,
#                          the Stealth theme and backups
#   uninstall.sh --purge   also remove config, state, backups, and the Stealth theme if this
#                          project installed it
#   --yes                  don't ask
#
# Root-owned dGPU files (from `sdvctl setup-gpu`) must be removed first with
# `sdvctl remove-gpu`; the uninstaller refuses to strand them.
set -uo pipefail

PURGE=0 YES=0
for arg in "$@"; do
  case $arg in
    --purge) PURGE=1 ;;
    --yes | -y) YES=1 ;;
    -h | --help) sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown option: $arg" >&2; exit 2 ;;
  esac
done

PLUGIN_ID=sandevistan.core
DATA=${XDG_DATA_HOME:-$HOME/.local/share}/sandevistan
BIN=$HOME/.local/bin
CONF=${XDG_CONFIG_HOME:-$HOME/.config}
STATE=${XDG_STATE_HOME:-$HOME/.local/state}/sandevistan
HYPR=$CONF/hypr
THEMES=$CONF/omarchy/themes
BACKUP=$DATA/backups/uninstall-$(date +%Y%m%d-%H%M%S)
MARK_BEGIN="-- >>> sandevistan >>>"
MARK_END="-- <<< sandevistan <<<"
say() { printf '▸ %s\n' "$*"; }
die() { printf '✕ %s\n' "$*" >&2; exit 1; }

# Only ever delete these exact paths, and only inside $HOME.
remove() {
  local p
  for p in "$@"; do
    case $p in "$HOME"/?*) ;; *) die "refusing to remove $p" ;; esac
    rm -rf -- "$p"
  done
}

for f in /etc/udev/rules.d/80-sandevistan-dgpu-pm.rules /etc/udev/rules.d/80-sandevistan-nvidia-pm.rules \
  /etc/modprobe.d/sandevistan-nvidia-rtd3.conf; do
  [[ -e $f ]] && die "root-owned dGPU files are installed ($f). Run 'sdvctl remove-gpu' first."
done

if ((!YES)); then
  echo "This removes SANDEVISTAN / STEALTH$( ((PURGE)) && echo ", its config, state and backups")."
  [[ -t 0 ]] || die "not a terminal: pass --yes"
  read -r -p "Continue? [y/N] " a
  [[ $a == [yY]* ]] || { echo "cancelled"; exit 1; }
fi

if [[ -x $BIN/sdvctl ]]; then
  say "returning to your AC mode"
  "$BIN/sdvctl" set sandevistan --no-anim --force -q >/dev/null 2>&1 || true
fi

say "stopping the daemon"
systemctl --user disable --now sandevistan.service >/dev/null 2>&1 || true
remove "$CONF/systemd/user/sandevistan.service"
systemctl --user daemon-reload >/dev/null 2>&1 || true

say "removing the Hyprland blocks"
mkdir -p "$BACKUP"
for f in "$HYPR/hyprland.lua" "$HYPR/bindings.lua"; do
  [[ -f $f ]] || continue
  grep -qxF -- "$MARK_BEGIN" "$f" || continue
  cp -L "$f" "$BACKUP/$(basename "$f")"
  # Remove exactly the block and the one blank line install.sh put before it.
  if ! python3 - "$f" "$MARK_BEGIN" "$MARK_END" <<'PY'; then
import sys
path, b, e = sys.argv[1:4]
text = open(path).read()
lines = text.split("\n")
bi = [i for i, l in enumerate(lines) if l.strip() == b]
ei = [i for i, l in enumerate(lines) if l.strip() == e]
if not (len(bi) == 1 and len(ei) == 1 and bi[0] < ei[0]):
    sys.exit(1)
start, end = bi[0], ei[0] + 1
if start > 0 and lines[start - 1].strip() == "":
    start -= 1
out = "\n".join(lines[:start] + lines[end:])
if text.endswith("\n") and not out.endswith("\n"):
    out += "\n"
with open(path, "r+") as f:  # in place: keeps inode, mode and symlinks
    f.write(out)
    f.truncate()
PY
    echo "  $f: markers damaged; left as is (remove the sandevistan block by hand)" >&2
  fi
done
remove "$HYPR/sandevistan-mode.lua"

say "removing the shell plugin"
omarchy plugin disable "$PLUGIN_ID" >/dev/null 2>&1 || true
remove "$CONF/omarchy/plugins/$PLUGIN_ID"
omarchy-shell -q shell rescanPlugins >/dev/null 2>&1 || true

say "removing the program"
for l in "$BIN/sdvctl" "$BIN/sdvd"; do
  [[ -L $l && $(readlink "$l") == "$DATA"/* ]] && remove "$l"
done
theme_ours=false; [[ -e $THEMES/stealth/.sandevistan ]] && theme_ours=true # the marker only install.sh writes
remove "$DATA/lib" "$DATA/plugin" "$DATA/system" "$DATA/sdvctl" "$DATA/sdvd" "$DATA/README.md" "$DATA/VERSION" "$DATA/install.json"

if ((PURGE)); then
  say "purging config and state"
  if [[ $theme_ours == true && -e $THEMES/stealth/.sandevistan ]]; then
    current=$(cat "${XDG_STATE_HOME:-$HOME/.local/state}/omarchy/current/theme.name" 2>/dev/null || true)
    if [[ $current == stealth ]]; then
      echo "  the Stealth theme is in use; kept (switch themes, then remove $THEMES/stealth)"
    else
      remove "$THEMES/stealth"
    fi
  fi
  remove "$CONF/sandevistan" "$STATE" "$DATA/uninstall.sh"
  remove "$DATA/backups"
  rmdir "$DATA" 2>/dev/null || true
else
  rmdir "$BACKUP" 2>/dev/null || true
fi

hyprctl reload >/dev/null 2>&1 || true
say "done$( ((PURGE)) || echo "; kept: your config ($CONF/sandevistan), the Stealth theme, backups in $DATA/backups")"
