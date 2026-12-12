#!/bin/bash
# SANDEVISTAN / STEALTH uninstaller.
#
#   uninstall.sh           remove the program, plugin, daemon, Hyprland blocks and shortcuts,
#                          and restore the theme you had before installing; keeps your config,
#                          the bundled themes and backups
#   uninstall.sh --purge   also remove config, state, backups, and the bundled themes' files
#                          (only files you haven't changed; anything you added or edited stays)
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
APPS=${XDG_DATA_HOME:-$HOME/.local/share}/applications
ICONS=${XDG_DATA_HOME:-$HOME/.local/share}/icons/hicolor/scalable/apps
MENU_EXT=$CONF/omarchy/extensions/omarchy-menu.jsonc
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

theme_before=$(jq -r '.theme_before // empty' "$DATA/install.json" 2>/dev/null || true)
current_theme() { cat "${XDG_STATE_HOME:-$HOME/.local/state}/omarchy/current/theme.name" 2>/dev/null || true; }

if [[ -x $BIN/sdvctl ]]; then
  # Leave the hardware in its normal (AC) state: profile, refresh rate, dGPU.
  say "returning to your AC mode"
  "$BIN/sdvctl" set sandevistan --no-anim --force -q >/dev/null 2>&1 || true
fi
if [[ -n $theme_before && $theme_before != "$(current_theme)" ]] &&
  [[ -d $THEMES/$theme_before || -d ${OMARCHY_PATH:-/usr/share/omarchy}/themes/$theme_before ]]; then
  say "restoring your theme: $theme_before"
  omarchy-theme-set "$theme_before" >/dev/null 2>&1 || echo "  could not restore it; pick one with: omarchy-theme-set <name>" >&2
fi

# Bundled themes are found by their manifest, so this works even without install.json.
managed_themes=()
for d in "$THEMES"/*/; do
  d=${d%/}
  [[ -f $d/.sandevistan && ! -L $d ]] && managed_themes+=("$(basename "$d")")
done
if ((PURGE)) && ((${#managed_themes[@]})); then
  say "removing the bundled themes' files"
  for t in "${managed_themes[@]}"; do
    if [[ $t == "$(current_theme)" ]]; then
      echo "  $t is your current theme; kept (switch themes, then run this again with --purge)" >&2
      continue
    fi
    r=$(python3 -I "$DATA/uninstall-themes.py" remove "$THEMES" "$t") || { echo "  $t: could not clean up; left as is" >&2; continue; }
    kept=$(jq -r '.kept | length' <<<"$r")
    ((kept)) && echo "  $t: kept $kept file(s) you added or changed, in $THEMES/$t"
  done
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

say "removing CONTROL DECK's launcher and menu entries"
omarchy-shell -q sandevistan-deck close >/dev/null 2>&1 || true
# Only our own launcher file (it carries our marker), and only our two menu lines.
if [[ -f $APPS/sandevistan-control-deck.desktop ]] && grep -qx 'X-Sandevistan-Owned=true' "$APPS/sandevistan-control-deck.desktop"; then
  remove "$APPS/sandevistan-control-deck.desktop"
  update-desktop-database "$APPS" >/dev/null 2>&1 || true
fi
[[ -f $ICONS/sandevistan-control-deck.svg ]] && remove "$ICONS/sandevistan-control-deck.svg"
menu_py=$DATA/uninstall-menu.py
[[ -f $menu_py ]] || menu_py=$DATA/lib/sdv/menu.py
if [[ -f $MENU_EXT && -f $menu_py ]] && [[ $(python3 -I "$menu_py" status "$MENU_EXT" 2>/dev/null) == present ]]; then
  mkdir -p "$BACKUP" && cp -L "$MENU_EXT" "$BACKUP/omarchy-menu.jsonc"
  python3 -I "$menu_py" remove "$MENU_EXT" >/dev/null || echo "  $MENU_EXT: couldn't remove the Sandevistan entry; delete its two marked lines by hand" >&2
  omarchy-menu refresh >/dev/null 2>&1 || true
fi

say "removing the shell plugin"
omarchy plugin disable "$PLUGIN_ID" >/dev/null 2>&1 || true
remove "$CONF/omarchy/plugins/$PLUGIN_ID"
omarchy-shell -q shell rescanPlugins >/dev/null 2>&1 || true

say "removing the program"
for l in "$BIN/sdvctl" "$BIN/sdvd"; do
  [[ -L $l && $(readlink "$l") == "$DATA"/* ]] && remove "$l"
done
remove "$DATA/lib" "$DATA/plugin" "$DATA/system" "$DATA/sdvctl" "$DATA/sdvd" "$DATA/README.md" "$DATA/VERSION" "$DATA/install.json" "$DATA/release-signers" "$DATA/rollback"

if ((PURGE)); then
  say "purging config and state"
  remove "$CONF/sandevistan" "$STATE" "$DATA/uninstall.sh" "$DATA/uninstall-themes.py" "$DATA/uninstall-menu.py"
  remove "${XDG_CACHE_HOME:-$HOME/.cache}/sandevistan"
  remove "$DATA/backups"
  rmdir "$DATA" 2>/dev/null || true
else
  rmdir "$BACKUP" 2>/dev/null || true
fi

hyprctl reload >/dev/null 2>&1 || true
kept_themes=$( ((${#managed_themes[@]})) && echo ", the bundled themes (${managed_themes[*]})")
say "done$( ((PURGE)) || echo "; kept: your config ($CONF/sandevistan)$kept_themes, backups in $DATA/backups")"
