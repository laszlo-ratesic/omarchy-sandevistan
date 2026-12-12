#!/bin/bash
# SANDEVISTAN / STEALTH installer for Omarchy.
#
#   ./install.sh [options]
#
#   --yes                 don't ask for confirmation
#   --dry-run             show what would change, change nothing
#   --no-bindings         don't add keyboard shortcuts
#   --bind-toggle COMBO   shortcut for switching   (default "SUPER + CTRL + ALT + S")
#   --bind-auto COMBO     shortcut for auto on/off (default "SUPER + SHIFT + CTRL + S")
#   --bind-deck COMBO     shortcut for CONTROL DECK (default "SUPER + SHIFT + CTRL + D")
#   --no-bar              don't put the indicator on the bar
#   --no-launcher         don't add CONTROL DECK to the app launcher and the Omarchy menu
#   --no-themes           don't install the bundled Sandevistan and Stealth themes
#
# Updating over an existing install keeps your earlier choices: shortcuts (and
# their keys), the bar indicator, the launcher entry and the themes stay as they
# are now, including anything you turned off. An option given here overrides that.
#
# User-level only: nothing here needs root. Idempotent: run it again to update.
# Every user file it edits is backed up first; `uninstall.sh` reverses it.
set -euo pipefail

VERSION=$(cat "$(dirname "$0")/VERSION" 2>/dev/null || echo 0.0.0)
SRC=$(cd "$(dirname "$0")" && pwd)
PLUGIN_ID=sandevistan.core
DATA=${XDG_DATA_HOME:-$HOME/.local/share}/sandevistan
BIN=$HOME/.local/bin
CONF=${XDG_CONFIG_HOME:-$HOME/.config}
STATE=${XDG_STATE_HOME:-$HOME/.local/state}/sandevistan
HYPR=$CONF/hypr
PLUGINS=$CONF/omarchy/plugins
THEMES=$CONF/omarchy/themes
UNITS=$CONF/systemd/user
APPS=${XDG_DATA_HOME:-$HOME/.local/share}/applications
ICONS=${XDG_DATA_HOME:-$HOME/.local/share}/icons/hicolor/scalable/apps
MENU_EXT=$CONF/omarchy/extensions/omarchy-menu.jsonc
BACKUP=$DATA/backups/$(date +%Y%m%d-%H%M%S)
MARK_BEGIN="-- >>> sandevistan >>>"
MARK_END="-- <<< sandevistan <<<"

YES=0 DRY=0 BINDINGS=1 BAR=1 THEME=1 LAUNCHER=1
SET_BINDINGS=0 SET_BAR=0 SET_THEME=0 SET_LAUNCHER=0 SET_TOGGLE=0 SET_AUTO=0 SET_DECK=0
BIND_TOGGLE="SUPER + CTRL + ALT + S"
BIND_AUTO="SUPER + SHIFT + CTRL + S"
BIND_DECK="SUPER + SHIFT + CTRL + D"
while (($#)); do
  case $1 in
    --yes | -y) YES=1 ;;
    --dry-run) DRY=1 ;;
    --no-bindings) BINDINGS=0; SET_BINDINGS=1 ;;
    --bind-toggle) BIND_TOGGLE=${2:?}; SET_TOGGLE=1; SET_BINDINGS=1; shift ;;
    --bind-auto) BIND_AUTO=${2:?}; SET_AUTO=1; SET_BINDINGS=1; shift ;;
    --bind-deck) BIND_DECK=${2:?}; SET_DECK=1; SET_BINDINGS=1; shift ;;
    --no-launcher) LAUNCHER=0; SET_LAUNCHER=1 ;;
    --no-bar) BAR=0; SET_BAR=1 ;;
    --no-themes | --no-theme) THEME=0; SET_THEME=1 ;;
    -h | --help) sed -n '2,23p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown option: $1 (see --help)" >&2; exit 2 ;;
  esac
  shift
done

hot() { printf '\033[38;2;255;77;0m▸\033[0m %s\n' "$*"; }
note() { printf '  %s\n' "$*"; }
warn() { printf '\033[38;2;255;182;39m!\033[0m %s\n' "$*" >&2; }
die() { printf '\033[38;2;255;92;92m✕\033[0m %s\n' "$*" >&2; exit 1; }

# Refuse to touch anything outside $HOME, ever.
inside_home() {
  case $1 in "$HOME"/?*) ;; *) die "refusing to touch $1 (outside \$HOME)" ;; esac
}
for p in "$DATA" "$CONF" "$STATE" "$BIN" "$APPS" "$ICONS"; do inside_home "$p"; done
[[ $HOME != *[\'\"\\]* ]] || die "\$HOME contains quote characters; not supported"

# ---------------------------------------------------------------------------
# 1. environment

missing=()
for cmd in hyprctl omarchy omarchy-shell jq python3 systemctl; do
  command -v "$cmd" >/dev/null || missing+=("$cmd")
done
((${#missing[@]} == 0)) || die "not an Omarchy session, or missing: ${missing[*]}"
[[ -f $HYPR/hyprland.lua && -f $HYPR/bindings.lua ]] ||
  die "Omarchy's Lua Hyprland config not found ($HYPR/hyprland.lua); Omarchy 4.x with Hyprland's Lua config is required"
python3 -c 'import sys, tomllib; sys.exit(sys.version_info < (3, 11))' 2>/dev/null ||
  die "Python 3.11 or newer is required"
python3 -c 'import gi; gi.require_version("Gio", "2.0")' 2>/dev/null ||
  die "python-gobject is required for the daemon (pacman -S python-gobject)"
omarchy_version=$(omarchy version 2>/dev/null | head -1 || true)
case $omarchy_version in
  4.* | "") ;;
  *) warn "tested with Omarchy 4.6 only; you have ${omarchy_version}" ;;
esac

optional=()
command -v pw-play >/dev/null || optional+=("pw-play (sound)")
command -v powerprofilesctl >/dev/null || optional+=("powerprofilesctl (power profiles)")
command -v brightnessctl >/dev/null || optional+=("brightnessctl (brightness)")

# A copy of this plugin under another id (an older version): replaced below.
legacy=()
for d in "$PLUGINS"/*/; do
  d=${d%/}
  [[ -f $d/Service.qml && -f $d/manifest.json ]] || continue
  [[ $(basename "$d") == "$PLUGIN_ID" ]] && continue
  grep -q 'target: "sandevistan"' "$d/Service.qml" 2>/dev/null && legacy+=("$(jq -r .id "$d/manifest.json")")
done

# Updating keeps the choices of the install being updated (see --help): what
# is there now wins over the defaults; an option given on the command line wins
# over both. Shortcuts and the bar are read from the live files, so one you
# removed by hand stays removed; the launcher and themes from install.json.
UPGRADE=0 KEPT=()
want_toggle=1 want_auto=1 want_deck=1
if [[ -f $DATA/install.json ]]; then
  UPGRADE=1
  prev_version=$(jq -r '.version // "0"' "$DATA/install.json" 2>/dev/null || echo 0)
  if ((!SET_BINDINGS)) && [[ -f $HYPR/bindings.lua ]]; then
    # The helper prints one fact per line; nothing it prints is ever run.
    while read -r fact kind combo; do
      case $fact in
        none) BINDINGS=0 ;;
        combo) case $kind in toggle) BIND_TOGGLE=$combo ;; auto) BIND_AUTO=$combo ;; deck) BIND_DECK=$combo ;; esac ;;
        off) case $kind in toggle) want_toggle=0 ;; auto) want_auto=0 ;; deck) want_deck=0 ;; esac ;;
      esac
    done < <(python3 - "$HYPR/bindings.lua" "$MARK_BEGIN" "$MARK_END" "$prev_version" <<'PY'
import re, sys
path, begin, end, prev = sys.argv[1:5]
lines = open(path, encoding="utf-8", errors="replace").read().splitlines()
try:
    block = lines[lines.index(begin) + 1:lines.index(end)]
except ValueError:
    block = None
def older(v, than):
    try:
        return tuple(int(x) for x in v.split(".")[:3]) < than
    except ValueError:
        return False
kinds = {"toggle": "Sandevistan / Stealth", "auto": "Sandevistan auto switching", "deck": "Sandevistan Control Deck"}
if block is None:
    print("none")  # no block: declined (--no-bindings) or removed by hand
else:
    for kind, desc in kinds.items():
        combo = None
        for l in block:
            m = re.match(r'\s*o\.bind\("([A-Za-z0-9_+ ]+)",\s*"' + re.escape(desc) + '"', l)
            if m:
                combo = m.group(1)
        if combo:
            print("combo", kind, combo)
        elif kind == "deck" and older(prev, (0, 1, 0)):
            pass  # releases before 0.1.0 had no CONTROL DECK shortcut: offer it
        else:
            print("off", kind)
PY
)
    ((BINDINGS)) || KEPT+=("no shortcuts")
  fi
  ((SET_TOGGLE)) && want_toggle=1
  ((SET_AUTO)) && want_auto=1
  ((SET_DECK)) && want_deck=1
  if ((!SET_BAR)) && [[ -f $CONF/omarchy/shell.json ]] &&
    [[ $(jq -r --arg id "$PLUGIN_ID" 'if (.bar.layout | type) == "object" then ([.bar.layout[] | .[]? | (.id? // .)] | index($id) != null) else "unknown" end' "$CONF/omarchy/shell.json" 2>/dev/null) == false ]]; then
    BAR=0; KEPT+=("no bar indicator")
  fi
  # 0.1.0 recorded the launcher as on even with --no-launcher, so look at the
  # entry itself: gone (declined, or deleted by hand) means keep it gone.
  if ((!SET_LAUNCHER)) && [[ ! -e $APPS/sandevistan-control-deck.desktop ]]; then
    LAUNCHER=0; KEPT+=("no launcher entry")
  fi
  if ((!SET_THEME)) && [[ $(jq -r '((.themes.sandevistan // "") + (.themes.stealth // "")) == ""' "$DATA/install.json" 2>/dev/null) == true ]]; then
    THEME=0; KEPT+=("no bundled themes")
  fi
fi

# Keyboard shortcuts: refuse a combination something else already uses.
check_combo() {
  local combo=$1 desc=$2
  [[ $combo =~ ^[A-Za-z0-9_+\ ]+$ ]] || { echo "invalid"; return; }
  python3 - "$combo" "$desc" <<'PY'
import json, subprocess, sys
combo, ours = sys.argv[1], sys.argv[2]
bits = {"SHIFT": 1, "CAPS": 2, "CTRL": 4, "CONTROL": 4, "ALT": 8, "MOD2": 16, "MOD3": 32, "SUPER": 64, "WIN": 64, "LOGO": 64, "MOD4": 64, "MOD5": 128}
parts = [p.strip().upper() for p in combo.split("+") if p.strip()]
mods, key = parts[:-1], parts[-1]
if not parts or any(m not in bits for m in mods):
    print("invalid"); sys.exit()
mask = sum(bits[m] for m in set(mods))
try:
    binds = json.loads(subprocess.run(["hyprctl", "binds", "-j"], capture_output=True, text=True, timeout=5).stdout or "[]")
except Exception:
    binds = []
for b in binds:
    if b.get("modmask") == mask and str(b.get("key", "")).upper() == key and b.get("description") != ours:
        print("taken by: " + (b.get("description") or b.get("arg") or "another binding")); sys.exit()
print("free")
PY
}
toggle_state=skip auto_state=skip deck_state=skip
if ((BINDINGS)); then
  if ((want_toggle)); then toggle_state=$(check_combo "$BIND_TOGGLE" "Sandevistan / Stealth"); else toggle_state=off; fi
  if ((want_auto)); then auto_state=$(check_combo "$BIND_AUTO" "Sandevistan auto switching"); else auto_state=off; fi
  if ((want_deck)); then deck_state=$(check_combo "$BIND_DECK" "Sandevistan Control Deck"); else deck_state=off; fi
fi

# The shell keeps a running plugin's file list and its keep-loaded service
# from startup, so an update that adds plugin files or changes the service
# only takes effect after the shell restarts (about a second; the desktop,
# windows and lock state are untouched). Decided here, done at the end.
shell_restart=0
if [[ -d $PLUGINS/$PLUGIN_ID ]]; then
  if ! diff -q <(cd "$PLUGINS/$PLUGIN_ID" && find . -type f | sort) <(cd "$SRC/plugin" && find . -type f | sort) >/dev/null ||
    ! cmp -s "$PLUGINS/$PLUGIN_ID/Service.qml" "$SRC/plugin/Service.qml" ||
    ! cmp -s "$PLUGINS/$PLUGIN_ID/DeckHost.qml" "$SRC/plugin/DeckHost.qml"; then
    shell_restart=1
  fi
fi
menu_state=skip
if ((LAUNCHER)); then
  if [[ -L $MENU_EXT ]] || { [[ -e $MENU_EXT ]] && [[ ! -f $MENU_EXT || ! -O $MENU_EXT ]]; }; then
    menu_state="skipped: $MENU_EXT is not a plain file you own"
  elif [[ -e $MENU_EXT ]] && ! grep -qx '[[:space:]]*{[[:space:]]*' "$MENU_EXT"; then
    menu_state="skipped: no opening-brace line in $MENU_EXT"
  else
    menu_state=ok
  fi
fi

# Bundled themes: where each would go, and what an update would change.
# Never writes into a theme that isn't ours (see lib/sdv/themes.py).
themes_py() { PYTHONPATH="$SRC/lib" python3 -m sdv.themes "$@"; }
current_theme=$(cat "${XDG_STATE_HOME:-$HOME/.local/state}/omarchy/current/theme.name" 2>/dev/null || true)
declare -A theme_plan=()
if ((THEME)); then
  for t in sandevistan stealth; do theme_plan[$t]=$(themes_py plan "$SRC/themes/$t" "$THEMES"); done
fi
describe_theme() { # describe_theme <id>
  jq -r --arg themes "$THEMES" '
    def n(a): (a|length);
    if .state == "blocked" then "left alone: you have your own \(.theme) and \(.theme)-sdv themes"
    else "\($themes)/\(.dir)"
      + (if .collision then "  (you have your own '"'"'\(.theme)'"'"' theme: untouched)" else "" end)
      + (if .state == "new" then "  new"
         else "  update: \(n(.add)+n(.update)+n(.remove)) file(s)"
           + (if n(.keep_modified) > 0 then ", keeping \(n(.keep_modified)) you changed" else "" end)
         end)
    end' <<<"${theme_plan[$1]}"
}

# ---------------------------------------------------------------------------
# 2. plan

echo
printf '\033[1mSANDEVISTAN / STEALTH %s\033[0m  ·  %s\n' "$VERSION" "${omarchy_version:+Omarchy $omarchy_version}"
echo "This installs, for your user only (no root):"
note "program        $DATA, commands sdvctl and sdvd in $BIN"
note "shell plugin   $PLUGINS/$PLUGIN_ID (transition overlay, bar indicator, CONTROL DECK)"
((shell_restart)) && note "               the Omarchy shell restarts once to load the new plugin files (about a second)"
note "daemon         $UNITS/sandevistan.service (user unit: AC power, resume, monitor hotplug)"
note "Hyprland       $HYPR/sandevistan-mode.lua, loaded by a marked block in hyprland.lua"
shortcut_line() { [[ $2 == off ]] && echo "$3 → off (kept as you have it)" || echo "$1 → $3 ($2)"; }
if ((BINDINGS)); then
  note "shortcuts      $(shortcut_line "$BIND_TOGGLE" "$toggle_state" switch)"
  note "               $(shortcut_line "$BIND_AUTO" "$auto_state" "auto on/off")"
  note "               $(shortcut_line "$BIND_DECK" "$deck_state" "CONTROL DECK")"
else
  note "shortcuts      none"
fi
if ((LAUNCHER)); then
  note "CONTROL DECK   app launcher entry in $APPS; Omarchy menu → Setup → Sandevistan ($menu_state)"
else
  note "CONTROL DECK   no launcher or menu entry (--no-launcher); open it with sdvctl panel"
fi
if ((THEME)); then
  note "themes         $(describe_theme sandevistan)"
  note "               $(describe_theme stealth)"
else
  note "themes         none (--no-themes)"
fi
note "config         ${CONF}/sandevistan/config.toml (kept if it exists)"
((UPGRADE && ${#KEPT[@]})) && note "your choices   kept: $(IFS=,; echo "${KEPT[*]}" | sed 's/,/, /g')"
((${#legacy[@]})) && note "replaces       older copy of this plugin: ${legacy[*]}"
note "backups        $BACKUP"
((${#optional[@]})) && warn "optional, not installed: ${optional[*]} (those features are skipped)"
echo "The dGPU power setup is separate and optional: sdvctl setup-gpu (asks for sudo)."
echo

if ((DRY)); then echo "dry run: nothing changed"; exit 0; fi
if ((!YES)); then
  [[ -t 0 ]] || die "not a terminal: pass --yes to install without confirmation"
  read -r -p "Install? [y/N] " answer
  [[ $answer == [yY]* ]] || { echo "cancelled"; exit 1; }
fi

# ---------------------------------------------------------------------------
# 3. install

backup() {
  [[ -e $1 ]] || return 0
  mkdir -p "$BACKUP"
  # -L: back up the content even when the file is a symlink into a dotfiles repo.
  cp -L "$1" "$BACKUP/$(echo "${1#"$HOME"/}" | tr / _)"
}

# Replace the marked block (or append one). Refuses if the markers are
# damaged, rather than guessing where a block ends.
put_block() {
  local file=$1 body=$2 tmp
  python3 - "$file" "$MARK_BEGIN" "$MARK_END" <<'PY' || die "$1: the sandevistan markers are damaged; fix or remove that block by hand"
import sys
lines = open(sys.argv[1]).read().splitlines()
b = [i for i, l in enumerate(lines) if l.strip() == sys.argv[2]]
e = [i for i, l in enumerate(lines) if l.strip() == sys.argv[3]]
sys.exit(0 if (not b and not e) or (len(b) == 1 and len(e) == 1 and b[0] < e[0]) else 1)
PY
  backup "$file"
  tmp=$(mktemp)
  awk -v b="$MARK_BEGIN" -v e="$MARK_END" '$0==b{skip=1} !skip{print} $0==e{skip=0}' "$file" | sed -e :a -e '/^\n*$/{$d;N;ba' -e '}' >"$tmp"
  printf '\n%s\n%s\n%s\n' "$MARK_BEGIN" "$body" "$MARK_END" >>"$tmp"
  cat "$tmp" >"$file" # keep the file's inode, owner and mode (and any symlink)
  rm -f "$tmp"
}

hot "program"
mkdir -p "$DATA" "$BIN" "$STATE"
stage=$(mktemp -d "$DATA/.install.XXXXXX")
cp -R "$SRC/lib" "$SRC/system" "$SRC/plugin" "$stage/"
cp "$SRC/bin/sdvctl" "$SRC/bin/sdvd" "$SRC/uninstall.sh" "$SRC/README.md" "$SRC/VERSION" "$stage/"
cp "$SRC/lib/sdv/themes.py" "$stage/uninstall-themes.py" # uninstall.sh --purge needs it after lib/ is gone
cp "$SRC/lib/sdv/menu.py" "$stage/uninstall-menu.py"     # and uninstall.sh needs this one for the menu entry
cp "$SRC/share/release-signers" "$stage/release-signers" # the keys sdvctl update trusts (lib/sdv/update.py)
find "$stage" -name __pycache__ -prune -exec rm -rf {} +
chmod +x "$stage/sdvctl" "$stage/sdvd" "$stage/uninstall.sh"
for item in lib system plugin sdvctl sdvd uninstall.sh uninstall-themes.py uninstall-menu.py release-signers README.md VERSION; do
  rm -rf "${DATA:?}/$item"
  mv "$stage/$item" "$DATA/$item"
done
rmdir "$stage"
ln -sfn "$DATA/sdvctl" "$BIN/sdvctl"
ln -sfn "$DATA/sdvd" "$BIN/sdvd"
sdvctl() { "$BIN/sdvctl" "$@"; }

declare -A theme_dir=([sandevistan]="" [stealth]="")
if ((THEME)); then
  hot "themes"
  mkdir -p "$THEMES"
  for t in sandevistan stealth; do
    r=$(themes_py install "$SRC/themes/$t" "$THEMES" "$VERSION")
    theme_dir[$t]=$(jq -r '.dir // ""' <<<"$r")
    if [[ -z ${theme_dir[$t]} ]]; then
      warn "$t theme not installed: $(describe_theme $t)"
    else
      note "$t → ${theme_dir[$t]}"
      jq -r '.keep_modified[]? | "    kept your changed " + .' <<<"$r"
    fi
  done
fi

hot "config and state"
if [[ ! -f $CONF/sandevistan/config.toml ]]; then
  sdvctl config show >/dev/null
  # Each mode uses its bundled theme. With --no-themes: a theme of that name
  # if you have one; otherwise Sandevistan keeps your current theme and
  # Stealth leaves the theme alone.
  for t in sandevistan stealth; do
    use=${theme_dir[$t]}
    if [[ -z $use ]]; then
      if [[ -d $THEMES/$t || -d ${OMARCHY_PATH:-/usr/share/omarchy}/themes/$t ]]; then use=$t
      elif [[ $t == sandevistan ]]; then use=$current_theme
      fi
    fi
    sdvctl config set "$t.theme" "$use" >/dev/null
    note "$t mode theme: ${use:-unchanged}"
  done
fi
sdvctl config check >/dev/null || warn "config has problems: sdvctl config check"
sdvctl sync -q >/dev/null 2>&1 || true # writes the mode and look state files

hot "Hyprland look module"
cp "$SRC/hypr/sandevistan-mode.lua" "$HYPR/sandevistan-mode.lua"
put_block "$HYPR/hyprland.lua" "-- SANDEVISTAN / STEALTH per-mode look (sdvctl). Remove this block, or run its uninstaller, to drop it.
pcall(dofile, \"$HYPR/sandevistan-mode.lua\")"

if ((BINDINGS)); then
  body="-- SANDEVISTAN / STEALTH keyboard shortcuts (install.sh --bind-toggle/--bind-auto/--no-bindings)"
  [[ $toggle_state == free ]] && body+=$'\n'"o.bind(\"$BIND_TOGGLE\", \"Sandevistan / Stealth\", \"$BIN/sdvctl toggle\")"
  [[ $auto_state == free ]] && body+=$'\n'"o.bind(\"$BIND_AUTO\", \"Sandevistan auto switching\", \"$BIN/sdvctl auto toggle\")"
  [[ $deck_state == free ]] && body+=$'\n'"o.bind(\"$BIND_DECK\", \"Sandevistan Control Deck\", \"$BIN/sdvctl panel toggle\")"
  [[ $toggle_state == free || $toggle_state == off ]] || warn "switch shortcut not added: $BIND_TOGGLE is $toggle_state (choose another with --bind-toggle)"
  [[ $auto_state == free || $auto_state == off ]] || warn "auto shortcut not added: $BIND_AUTO is $auto_state (choose another with --bind-auto)"
  [[ $deck_state == free || $deck_state == off ]] || warn "CONTROL DECK shortcut not added: $BIND_DECK is $deck_state (choose another with --bind-deck)"
  put_block "$HYPR/bindings.lua" "$body"
fi

hot "shell plugin"
for old in "${legacy[@]}"; do
  [[ $old =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ && -n $old ]] || continue
  omarchy plugin disable "$old" >/dev/null 2>&1 || true
  mkdir -p "$BACKUP/plugins" && mv "$PLUGINS/$old" "$BACKUP/plugins/$old"
  if [[ -f $CONF/omarchy/shell.json ]]; then
    # Its records too, so the shell isn't left pointing at a missing plugin.
    backup "$CONF/omarchy/shell.json"
    tmp=$(mktemp)
    jq --arg id "$old" '(.plugins //= []) | .plugins |= map(select(.id != $id))
      | if .bar.layout then .bar.layout |= with_entries(.value |= map(select(.id != $id))) else . end' \
      "$CONF/omarchy/shell.json" >"$tmp" && cat "$tmp" >"$CONF/omarchy/shell.json"
    rm -f "$tmp"
  fi
  note "replaced $old (kept in $BACKUP/plugins)"
done
mkdir -p "$PLUGINS"
pstage=$(mktemp -d "$PLUGINS/.$PLUGIN_ID.XXXXXX")
cp -R "$SRC/plugin/." "$pstage/"
rm -rf "${PLUGINS:?}/$PLUGIN_ID"
mv "$pstage" "$PLUGINS/$PLUGIN_ID"
omarchy plugin validate "$PLUGINS/$PLUGIN_ID" >/dev/null || die "plugin failed Omarchy's validation"
omarchy-shell -q shell rescanPlugins >/dev/null 2>&1 || omarchy-shell -q shell reloadPlugins >/dev/null 2>&1 || true
enabled=0
for _ in $(seq 1 20); do
  if ((BAR)); then
    out=$(omarchy-shell shell putBarWidget "$PLUGIN_ID" '{"after":"omarchy.monitor"}' 2>&1 || true)
    [[ $out == ok ]] || out=$(omarchy-shell shell putBarWidget "$PLUGIN_ID" '{"section":"right"}' 2>&1 || true)
  else
    out=$(omarchy-shell shell enablePlugin "$PLUGIN_ID" '{}' 2>&1 || true)
  fi
  [[ $out == ok ]] && { enabled=1; break; }
  sleep 0.5
done
((enabled)) || warn "couldn't enable the plugin yet ($out); run: omarchy plugin enable $PLUGIN_ID"
if ((!BAR)) && [[ -f $CONF/omarchy/shell.json ]]; then
  # Enabling places a bar widget by default; take just ours back off.
  backup "$CONF/omarchy/shell.json"
  tmp=$(mktemp)
  jq --arg id "$PLUGIN_ID" 'if .bar.layout then .bar.layout |= with_entries(.value |= map(select(.id != $id))) else . end' \
    "$CONF/omarchy/shell.json" >"$tmp" && cat "$tmp" >"$CONF/omarchy/shell.json"
  rm -f "$tmp"
fi

hot "CONTROL DECK access"
deck_launcher=false deck_menu=false
if ((LAUNCHER)); then
  mkdir -p "$APPS" "$ICONS"
  sed "s|@SDVCTL@|$BIN/sdvctl|" "$SRC/share/sandevistan-control-deck.desktop" >"$APPS/sandevistan-control-deck.desktop"
  cp "$SRC/share/sandevistan-control-deck.svg" "$ICONS/sandevistan-control-deck.svg"
  update-desktop-database "$APPS" >/dev/null 2>&1 || true
  gtk-update-icon-cache -q "${ICONS%/scalable/apps}" >/dev/null 2>&1 || true
  deck_launcher=true
  note "app launcher → Sandevistan Control Deck"
  if [[ $menu_state == ok ]]; then
    mkdir -p "$(dirname "$MENU_EXT")"
    backup "$MENU_EXT"
    if python3 -I "$SRC/lib/sdv/menu.py" add "$MENU_EXT" "'$BIN/sdvctl' panel open" >/dev/null; then
      deck_menu=true
      omarchy-menu refresh >/dev/null 2>&1 || true
      note "Omarchy menu → Setup → Sandevistan"
    else
      warn "Omarchy menu entry not added; open CONTROL DECK with sdvctl panel"
    fi
  else
    warn "Omarchy menu entry $menu_state"
  fi
else
  note "no launcher or menu entry (--no-launcher)"
fi

hot "daemon"
mkdir -p "$UNITS"
cp "$SRC/systemd/sandevistan.service" "$UNITS/"
systemctl --user daemon-reload
systemctl --user enable sandevistan.service >/dev/null 2>&1
systemctl --user restart sandevistan.service

hot "validating Hyprland config"
hyprctl reload >/dev/null
errs=$(hyprctl configerrors 2>/dev/null || true)
if [[ -n ${errs//[[:space:]]/} && $errs != "no errors" ]]; then
  warn "Hyprland reports: $errs"
  if [[ -d $BACKUP ]]; then
    for f in hyprland.lua bindings.lua; do
      b="$BACKUP/$(echo "${HYPR#"$HOME"/}/$f" | tr / _)"
      [[ -f $b ]] && cat "$b" >"$HYPR/$f"
    done
    hyprctl reload >/dev/null
    die "restored your Hyprland files from $BACKUP; please report this"
  fi
fi

if ((shell_restart)); then
  hot "restarting the Omarchy shell to load the new plugin files"
  if command -v omarchy-restart-shell >/dev/null && omarchy-restart-shell >/dev/null 2>&1; then
    note "done"
  else
    warn "couldn't restart the shell; log out and back in to load CONTROL DECK"
  fi
fi

# What uninstall.sh needs to know.
# theme_before is the theme you had before the first install; uninstall
# restores it. Kept across updates.
before=$(jq -r '.theme_before // empty' "$DATA/install.json" 2>/dev/null || true)
[[ -f $DATA/install.json ]] || before=$current_theme
jq -n --arg v "$VERSION" --arg id "$PLUGIN_ID" --arg before "$before" \
  --arg st "${theme_dir[sandevistan]}" --arg sl "${theme_dir[stealth]}" \
  --arg backup "$BACKUP" --arg at "$(date -Is)" \
  --argjson launcher "$deck_launcher" --argjson menu "$deck_menu" \
  --arg bt "$([[ $toggle_state == free ]] && echo "$BIND_TOGGLE")" \
  --arg ba "$([[ $auto_state == free ]] && echo "$BIND_AUTO")" \
  --arg bd "$([[ $deck_state == free ]] && echo "$BIND_DECK")" \
  --argjson bar "$BAR" --argjson themes_on "$THEME" --argjson launcher_on "$LAUNCHER" \
  '{version: $v, plugin: $id, theme_before: $before, themes: {sandevistan: $st, stealth: $sl},
    deck: {launcher: $launcher, menu: $menu}, last_backup: $backup, installed_at: $at,
    options: {shortcuts: {toggle: ($bt | select(. != "") // null), auto: ($ba | select(. != "") // null),
                          deck: ($bd | select(. != "") // null)},
              bar: ($bar == 1), launcher: ($launcher_on == 1), themes: ($themes_on == 1)}}' \
  >"$DATA/install.json.new"
if [[ -f $DATA/install.json ]]; then
  # Keep theme dirs recorded by earlier installs when this run skipped themes.
  jq -s '.[1] as $new | .[0] as $old | $new
    | .themes.sandevistan = ($new.themes.sandevistan | if . == "" then ($old.themes.sandevistan // "") else . end)
    | .themes.stealth = ($new.themes.stealth | if . == "" then ($old.themes.stealth // "") else . end)' \
    "$DATA/install.json" "$DATA/install.json.new" >"$DATA/install.json.tmp" && mv "$DATA/install.json.tmp" "$DATA/install.json.new"
fi
mv "$DATA/install.json.new" "$DATA/install.json"

echo
[[ -d $BACKUP ]] && hot "backups in $BACKUP"
hot "done. Try: sdvctl panel   ·   sdvctl doctor   ·   $([[ $toggle_state == free ]] && echo "$BIND_TOGGLE" || echo "sdvctl toggle")"
if [[ -n $(python3 -c "import sys; sys.path.insert(0, '$DATA/lib'); from sdv import core; g = core.find_gpu(); print(g.address if g and not g.writable() else '')" 2>/dev/null) ]]; then
  hot "optional: dGPU power management needs a one-time root setup: sdvctl setup-gpu (then reboot)"
fi
