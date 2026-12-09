#!/bin/bash
# Installer/uninstaller test in a throwaway $HOME with stub session tools.
# Never touches the real home, session, shell or Hyprland: every Omarchy,
# Hyprland and systemd command is a stub that only logs its arguments.
#
#   tests/install-sandbox.sh        (needs bash, python3, jq)
set -uo pipefail
SRC=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d "${TMPDIR:-/tmp}/sdv-install-test.XXXXXX")
trap 'rm -rf -- "$T"' EXIT
pass=0 fail=0
ok() { printf '  \033[32m✓\033[0m %s\n' "$1"; pass=$((pass + 1)); }
bad() { printf '  \033[31m✕\033[0m %s\n' "$1"; fail=$((fail + 1)); }
check() { if eval "$2"; then ok "$1"; else bad "$1"; fi; }

# --- stubs --------------------------------------------------------------
STUB=$T/stubs
mkdir -p "$STUB"
cat >"$STUB/hyprctl" <<'EOF'
#!/bin/bash
echo "hyprctl $*" >>"$STUB_LOG"
case "$1 ${2:-}" in
  "binds -j") cat "${STUB_BINDS:-/dev/null}" 2>/dev/null || echo '[]' ;;
  "monitors -j") echo '[]' ;;
  "getoption"*) echo '{"bool": true}' ;;
  "configerrors"*) echo "${STUB_CONFIGERRORS:-}" ;;
esac
exit 0
EOF
cat >"$STUB/omarchy" <<'EOF'
#!/bin/bash
echo "omarchy $*" >>"$STUB_LOG"
[[ $1 == version ]] && echo "4.6.0"
exit 0
EOF
cat >"$STUB/omarchy-shell" <<'EOF'
#!/bin/bash
echo "omarchy-shell $*" >>"$STUB_LOG"
[[ $* == *putBarWidget* || $* == *enablePlugin* ]] && echo ok
exit 0
EOF
cat >"$STUB/systemctl" <<'EOF'
#!/bin/bash
echo "systemctl $*" >>"$STUB_LOG"
[[ $* == *is-active* ]] && echo active
exit 0
EOF
# omarchy-theme-set behaves like the real one as far as state goes: it
# records the theme as current if that theme exists.
cat >"$STUB/omarchy-theme-set" <<'EOF'
#!/bin/bash
echo "omarchy-theme-set $*" >>"$STUB_LOG"
[[ -d $HOME/.config/omarchy/themes/$1 ]] || exit 1
echo "$1" >"$HOME/.local/state/omarchy/current/theme.name"
EOF
for t in omarchy-notification-send omarchy-hyprland-monitor-resolution powerprofilesctl busctl pgrep owe brightnessctl pw-play; do
  # shellcheck disable=SC2016 # $* and $STUB_LOG belong to the generated stub
  printf '#!/bin/bash\necho "%s $*" >>"$STUB_LOG"\nexit 1\n' "$t" >"$STUB/$t"
done
chmod +x "$STUB"/*

# The sandbox PATH: the stubs, then /usr/bin minus everything that could reach
# the real session, hardware or privileges (Omarchy and Hyprland commands,
# systemd/D-Bus clients, audio, backlight, sudo). A command the stubs don't
# cover is simply not found, so it can never run for real.
SAFE=$T/safebin
mkdir -p "$SAFE"
for f in /usr/bin/*; do
  n=${f##*/}
  case $n in
    omarchy* | hypr* | owe | qs | quickshell | makoctl | notify-send | systemctl | systemd-* | busctl | loginctl | \
      pw-* | pipewire* | wpctl | paplay | pactl | brightnessctl | grim | gpu-screen-recorder | sudo | doas | pkexec | \
      su | udevadm | mkinitcpio | limine* | powerprofilesctl | nmcli | bluetoothctl | uwsm* | gdbus | dbus-*) continue ;;
  esac
  ln -s "$f" "$SAFE/$n"
done

fresh_home() {
  H=$T/home-$1
  mkdir -p "$H/.config/hypr" "$H/.config/omarchy/themes/tokyo-night" "$H/.local/state/omarchy/current"
  printf -- '-- my hyprland\nrequire("mine")\n' >"$H/.config/hypr/hyprland.lua"
  printf -- '-- my bindings\no.bind("SUPER + RETURN", "Terminal", "foot")\n' >"$H/.config/hypr/bindings.lua"
  echo '{"plugins": [], "bar": {"layout": {"right": [{"id": "omarchy.clock"}]}}}' >"$H/.config/omarchy/shell.json"
  echo tokyo-night >"$H/.local/state/omarchy/current/theme.name"
  cp "$H/.config/hypr/hyprland.lua" "$T/orig-hyprland-$1"
  cp "$H/.config/hypr/bindings.lua" "$T/orig-bindings-$1"
}
run_in() { # run_in HOME cmd...
  local h=$1; shift
  mkdir -p "$T/run"
  # A private runtime dir: no route to the real session's shell socket or lock.
  env -i HOME="$h" PATH="$STUB:$SAFE" STUB_LOG="$T/log" STUB_BINDS="${STUB_BINDS:-}" \
    XDG_RUNTIME_DIR="$T/run" TERM=dumb NO_COLOR=1 OMARCHY_PATH=/nonexistent "$@"
}

echo "install.sh / uninstall.sh sandbox ($T)"

# --- 0. the sandbox can't reach anything real -----------------------------------
check "real Omarchy commands unreachable" "! run_in '$T' bash -c 'command -v omarchy-hyprland-monitor-persist omarchy-boot-rebuild omarchy-toggle-animations' >/dev/null"
check "session tools are stubs" "[[ \$(run_in '$T' bash -c 'command -v hyprctl omarchy-theme-set systemctl busctl') == \"\$(printf '%s\\n' '$STUB/hyprctl' '$STUB/omarchy-theme-set' '$STUB/systemctl' '$STUB/busctl')\" ]]"
check "privilege tools unreachable" "! run_in '$T' bash -c 'command -v sudo || command -v pkexec' >/dev/null"

# --- 1. dry run changes nothing --------------------------------------------
fresh_home dry
run_in "$H" bash "$SRC/install.sh" --dry-run >"$T/out" 2>&1
check "dry run exits 0" "[[ $? -eq 0 ]]"
check "dry run leaves hyprland.lua untouched" "cmp -s '$T/orig-hyprland-dry' '$H/.config/hypr/hyprland.lua'"
check "dry run creates no program dir" "[[ ! -e '$H/.local/share/sandevistan' ]]"
check "non-interactive install without --yes refuses" "! run_in '$H' bash '$SRC/install.sh' </dev/null >/dev/null 2>&1"

# --- 2. clean install ---------------------------------------------------------
fresh_home a
run_in "$H" bash "$SRC/install.sh" --yes >"$T/out-a1" 2>&1
rc=$?
check "clean install exits 0" "[[ $rc -eq 0 ]] || { cat '$T/out-a1'; false; }"
check "sdvctl linked" "[[ -L '$H/.local/bin/sdvctl' && -x '$H/.local/share/sandevistan/sdvctl' ]]"
check "plugin installed" "[[ -f '$H/.config/omarchy/plugins/sandevistan.core/manifest.json' ]]"
check "plugin put on the bar natively" "grep -q 'putBarWidget sandevistan.core' '$T/log'"
check "daemon unit installed" "[[ -f '$H/.config/systemd/user/sandevistan.service' ]]"
check "look module loaded by one block" "[[ \$(grep -c 'sandevistan-mode.lua' '$H/.config/hypr/hyprland.lua') -eq 1 ]]"
check "user's hyprland lines kept" "grep -q 'require(\"mine\")' '$H/.config/hypr/hyprland.lua'"
check "both shortcuts added" "[[ \$(grep -c 'sdvctl' '$H/.config/hypr/bindings.lua') -eq 2 ]]"
TH=$H/.config/omarchy/themes
check "both bundled themes installed" "[[ -f '$TH/sandevistan/colors.toml' && -f '$TH/stealth/colors.toml' ]]"
check "bundled backgrounds and loops installed" "[[ \$(ls '$TH/sandevistan/backgrounds/'*.jpg | wc -l) -eq 4 && \$(ls '$TH/sandevistan/backgrounds/loops/'*.mp4 | wc -l) -eq 4 ]]"
check "theme manifests record every file" "[[ \$(jq '.files|length' '$TH/sandevistan/.sandevistan') -eq \$(cd '$SRC/themes/sandevistan' && find . -type f | wc -l) ]]"
check "modes use the bundled themes" "run_in '$H' '$H/.local/bin/sdvctl' config get sandevistan.theme | grep -qx sandevistan && run_in '$H' '$H/.local/bin/sdvctl' config get stealth.theme | grep -qx stealth"
check "previous theme recorded" "jq -e '.theme_before == \"tokyo-night\"' '$H/.local/share/sandevistan/install.json' >/dev/null"
check "config valid" "run_in '$H' '$H/.local/bin/sdvctl' config check >/dev/null"
check "install manifest written" "jq -e '.plugin == \"sandevistan.core\"' '$H/.local/share/sandevistan/install.json' >/dev/null"
check "backups taken" "ls '$H/.local/share/sandevistan/backups/'*/.config_hypr_hyprland.lua >/dev/null 2>&1"
check "look state written" "[[ -f '$H/.local/state/sandevistan/look' ]]"

# --- 3. repeated install is idempotent -----------------------------------
cp "$H/.config/hypr/hyprland.lua" "$T/after1-h"; cp "$H/.config/hypr/bindings.lua" "$T/after1-b"
echo '[general]
# my comment
volume = 0.3' >"$H/.config/sandevistan/config.toml"
sleep 1 # distinct backup directory
run_in "$H" bash "$SRC/install.sh" --yes >"$T/out-a2" 2>&1
check "second install exits 0" "[[ $? -eq 0 ]]"
check "hyprland.lua identical after reinstall" "cmp -s '$T/after1-h' '$H/.config/hypr/hyprland.lua'"
check "bindings.lua identical after reinstall" "cmp -s '$T/after1-b' '$H/.config/hypr/bindings.lua'"
check "user config preserved" "grep -q '# my comment' '$H/.config/sandevistan/config.toml' && grep -q 'volume = 0.3' '$H/.config/sandevistan/config.toml'"

# --- 3b. updates respect what the user changed in a bundled theme ---------
echo '# my tweak' >>"$TH/sandevistan/colors.toml"; cp "$TH/sandevistan/colors.toml" "$T/tweaked"
rm "$TH/sandevistan/backgrounds/3-tokyo-tower.jpg"
echo mine >"$TH/sandevistan/backgrounds/9-my-own.jpg"
# A next release that changes Stealth's palette and drops one wallpaper.
S2=$T/src-next; mkdir -p "$S2"
cp -R "$SRC"/{bin,lib,plugin,system,systemd,hypr,themes,install.sh,uninstall.sh,VERSION,README.md} "$S2/"
echo '# next release' >>"$S2/themes/stealth/colors.toml"
rm "$(ls "$S2"/themes/stealth/backgrounds/*.jpg | head -1)"
run_in "$H" bash "$S2/install.sh" --yes >"$T/out-a3" 2>&1
check "update exits 0" "[[ $? -eq 0 ]] || { cat '$T/out-a3'; false; }"
check "update keeps a file the user edited" "cmp -s '$T/tweaked' '$TH/sandevistan/colors.toml'"
check "update reports the kept file" "grep -q 'kept your changed colors.toml' '$T/out-a3'"
check "update doesn't restore a wallpaper the user deleted" "[[ ! -e '$TH/sandevistan/backgrounds/3-tokyo-tower.jpg' ]]"
check "update leaves a user-added file alone" "[[ \$(cat '$TH/sandevistan/backgrounds/9-my-own.jpg') == mine ]]"
check "update replaces an unmodified bundled file" "cmp -s '$S2/themes/stealth/colors.toml' '$TH/stealth/colors.toml'"
check "update removes a bundled file the release dropped" "[[ \$(ls '$TH/stealth/backgrounds' | wc -l) -eq \$(ls '$S2/themes/stealth/backgrounds' | wc -l) ]]"

# --- 4. uninstall restores the user's files byte for byte ------------------
run_in "$H" bash "$H/.local/share/sandevistan/uninstall.sh" --yes >"$T/out-u" 2>&1
check "uninstall exits 0" "[[ $? -eq 0 ]] || { cat '$T/out-u'; false; }"
check "hyprland.lua restored exactly" "cmp -s '$T/orig-hyprland-a' '$H/.config/hypr/hyprland.lua'"
check "bindings.lua restored exactly" "cmp -s '$T/orig-bindings-a' '$H/.config/hypr/bindings.lua'"
check "plugin disabled natively" "grep -q 'omarchy plugin disable sandevistan.core' '$T/log'"
check "plugin removed" "[[ ! -e '$H/.config/omarchy/plugins/sandevistan.core' ]]"
check "commands removed" "[[ ! -e '$H/.local/bin/sdvctl' ]]"
check "config kept without --purge" "[[ -f '$H/.config/sandevistan/config.toml' ]]"
check "unrelated theme untouched" "[[ -d '$H/.config/omarchy/themes/tokyo-night' ]]"
check "uninstall restores the theme from before install" "[[ \$(cat '$H/.local/state/omarchy/current/theme.name') == tokyo-night ]]"
check "bundled themes kept without --purge" "[[ -f '$TH/sandevistan/.sandevistan' && -f '$TH/stealth/.sandevistan' ]]"
check "uninstaller kept for --purge" "[[ -x '$H/.local/share/sandevistan/uninstall.sh' ]]"
run_in "$H" bash "$H/.local/share/sandevistan/uninstall.sh" --yes --purge >"$T/out-p" 2>&1
check "purge removes config, state, data" "[[ ! -e '$H/.config/sandevistan' && ! -e '$H/.local/state/sandevistan' && ! -e '$H/.local/share/sandevistan' ]]"
check "purge removes an untouched bundled theme" "[[ ! -e '$TH/stealth' ]]"
check "purge keeps the user's edits and additions" "cmp -s '$T/tweaked' '$TH/sandevistan/colors.toml' && [[ -f '$TH/sandevistan/backgrounds/9-my-own.jpg' ]]"
check "purge removes the bundled files the user didn't touch" "[[ ! -e '$TH/sandevistan/backgrounds/1-golden-gai.jpg' && ! -e '$TH/sandevistan/.sandevistan' ]]"
check "purge leaves Omarchy state alone" "[[ -f '$H/.local/state/omarchy/current/theme.name' ]]"

# --- 5. existing user files are respected ---------------------------------
fresh_home b
mkdir -p "$H/.config/omarchy/themes/stealth"
echo 'accent = "#ff0000"' >"$H/.config/omarchy/themes/stealth/colors.toml"
cat >"$T/binds.json" <<'EOF'
[{"modmask": 76, "key": "S", "description": "My screenshot tool", "arg": "x"}]
EOF
STUB_BINDS=$T/binds.json run_in "$H" bash "$SRC/install.sh" --yes >"$T/out-b" 2>&1
check "install with conflicts exits 0" "[[ $? -eq 0 ]]"
check "user's own 'stealth' theme untouched" "[[ \$(cat '$H/.config/omarchy/themes/stealth/colors.toml') == 'accent = \"#ff0000\"' && ! -e '$H/.config/omarchy/themes/stealth/.sandevistan' ]]"
check "bundled Stealth installed beside it as stealth-sdv" "[[ -f '$H/.config/omarchy/themes/stealth-sdv/.sandevistan' ]]"
check "Stealth mode uses the bundled copy" "run_in '$H' '$H/.local/bin/sdvctl' config get stealth.theme | grep -qx stealth-sdv"
check "plan names the collision" "grep -q \"you have your own 'stealth' theme\" '$T/out-b'"
check "taken shortcut not added" "! grep -q 'SUPER + CTRL + ALT + S' '$H/.config/hypr/bindings.lua'"
check "free shortcut added" "grep -q 'SUPER + SHIFT + CTRL + S' '$H/.config/hypr/bindings.lua'"
check "conflict explained" "grep -q 'My screenshot tool' '$T/out-b'"
run_in "$H" bash "$H/.local/share/sandevistan/uninstall.sh" --yes --purge >/dev/null 2>&1
check "purge keeps a theme it didn't install" "[[ -f '$H/.config/omarchy/themes/stealth/colors.toml' ]]"
check "purge removes the -sdv copy" "[[ ! -e '$H/.config/omarchy/themes/stealth-sdv' ]]"

# --- 6. damaged markers: refuse rather than guess -------------------------
fresh_home c
printf -- '-- mine\n-- >>> sandevistan >>>\nimportant_user_line()\n' >"$H/.config/hypr/hyprland.lua"
cp "$H/.config/hypr/hyprland.lua" "$T/damaged"
run_in "$H" bash "$SRC/install.sh" --yes >"$T/out-c" 2>&1
check "install refuses damaged markers" "[[ $? -ne 0 ]] && grep -q 'markers are damaged' '$T/out-c'"
check "damaged file untouched" "cmp -s '$T/damaged' '$H/.config/hypr/hyprland.lua'"

# --- 7. options --------------------------------------------------------------
fresh_home d
: >"$T/log"
run_in "$H" bash "$SRC/install.sh" --yes --no-bindings --no-themes --no-bar >"$T/out-d" 2>&1
check "options install exits 0" "[[ $? -eq 0 ]] || { cat '$T/out-d'; false; }"
check "--no-bindings adds no shortcuts" "cmp -s '$T/orig-bindings-d' '$H/.config/hypr/bindings.lua'"
check "--no-themes installs no theme" "[[ ! -e '$H/.config/omarchy/themes/stealth' && ! -e '$H/.config/omarchy/themes/sandevistan' ]]"
check "--no-themes: Sandevistan keeps the current theme" "run_in '$H' '$H/.local/bin/sdvctl' config get sandevistan.theme | grep -qx tokyo-night"
check "--no-themes: Stealth leaves the theme alone" "[[ -z \$(run_in '$H' '$H/.local/bin/sdvctl' config get stealth.theme) ]]"
check "custom theme accepted" "run_in '$H' '$H/.local/bin/sdvctl' config set stealth.theme tokyo-night >/dev/null && run_in '$H' '$H/.local/bin/sdvctl' config check >/dev/null"
check "--no-bar enables without placing" "grep -q 'enablePlugin sandevistan.core' '$T/log' && ! grep -q 'sandevistan.core' '$H/.config/omarchy/shell.json'"

# --- 8. missing dependencies are detected up front -------------------------
fresh_home e
MIN=$T/minbin
mkdir -p "$MIN"
for c in bash cat dirname python3 jq date sed mkdir grep tr head basename; do ln -s "$(command -v "$c")" "$MIN/$c"; done
env -i HOME="$H" PATH="$MIN" XDG_RUNTIME_DIR="$T/run" bash "$SRC/install.sh" --yes >"$T/out-e" 2>&1
check "no Omarchy session: refuses cleanly" "[[ $? -ne 0 ]] && grep -q 'not an Omarchy session' '$T/out-e' && [[ ! -e '$H/.local/share/sandevistan' ]]"

echo "$pass passed, $fail failed"
((fail == 0))
