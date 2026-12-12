#!/bin/bash
# CONTROL DECK → Install, end to end, isolated. The real deck (the plugin as
# installed in a throwaway HOME) runs in a nested Hyprland with a stand-in for
# the shell's IPC socket. It checks for an update, installs it the way its
# Install button does (`sdvctl update --background`), and the test follows the
# handoff: the detached update, the shell restart (a stub that restarts only
# this harness's shell), the deck reopening on SYSTEM with the result, then
# `sdvctl update --rollback`. Every Omarchy, Hyprland and systemd command the
# update could reach is a stub; the running desktop, shell and install are
# never touched (the script checks that before it starts).
#
#   tests/deck-update-handoff.sh               self-test: a throwaway release key,
#                                              this checkout as 0.0.1 → 0.0.2, and a
#                                              0.0.3 whose installer fails
#   tests/deck-update-handoff.sh FEED VERSION  a real signed release in a local feed
#                                              (tools/stage-release.sh), verified by
#                                              this checkout's share/release-signers;
#                                              FEED "github": the published release
#
# Needs a Wayland session with Hyprland, qs, grim, ssh-keygen, jq, python3.
# SDV_SHOTS=DIR (a new folder) keeps a screenshot of each deck state;
# SDV_KEEP=1 keeps the sandbox for debugging.
set -euo pipefail
SRC=$(cd "$(dirname "$0")/.." && pwd)
FEED_IN=${1:-} WANT=${2:-}
[[ -z $FEED_IN || ( ( -d $FEED_IN || $FEED_IN == github ) && $WANT =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ) ]] || { echo "usage: $0 [FEED VERSION]" >&2; exit 2; }
for c in Hyprland hyprctl qs grim ssh-keygen jq python3 setsid; do command -v "$c" >/dev/null || { echo "needs $c" >&2; exit 2; }; done
[[ -n ${XDG_RUNTIME_DIR:-} && -n ${WAYLAND_DISPLAY:-} ]] || { echo "needs a Wayland session" >&2; exit 2; }
if [[ -n ${SDV_SHOTS:-} ]]; then mkdir "$SDV_SHOTS" || { echo "SDV_SHOTS must be a new folder" >&2; exit 2; }; fi
SHELL_DIR=${OMARCHY_SHELL_DIR:-/usr/share/omarchy/shell}
QS=$(command -v qs)

# Short: Unix socket paths under $T/run/hypr/<signature>/ must fit in 108 bytes.
T=$(mktemp -d "${TMPDIR:-/tmp}/sdvh.XXXXXX")
HYPR_PID=""
cleanup() {
  if [[ -f $T/qs.pid ]]; then
    local p; p=$(cat "$T/qs.pid")
    if grep -qzF -- "$T/qs" "/proc/$p/cmdline" 2>/dev/null; then kill "$p" 2>/dev/null || true; fi
  fi
  [[ -n $HYPR_PID ]] && kill "$HYPR_PID" 2>/dev/null || true
  sleep 0.3
  if [[ -n ${SDV_KEEP:-} ]]; then echo "kept: $T"; return; fi
  [[ -n $T && -d $T && $T == "${TMPDIR:-/tmp}"/sdvh.* ]] && rm -rf -- "$T"
}
trap cleanup EXIT
pass=0 fail=0
ok() { printf '  \033[32m✓\033[0m %s\n' "$1"; pass=$((pass + 1)); }
bad() { printf '  \033[31m✕\033[0m %s\n' "$1"; fail=$((fail + 1)); }
check() { if eval "$2"; then ok "$1"; else bad "$1"; fi; }
until_ok() { # until_ok SECONDS cmd...: true once cmd succeeds
  local end=$((SECONDS + $1)); shift
  while ((SECONDS < end)); do "$@" >/dev/null 2>&1 && return 0; sleep 0.25; done
  return 1
}

# --- stubs: nothing here can reach the real session -------------------------
STUB=$T/stubs; mkdir -p "$STUB" "$T/run"
# Qt ignores a runtime dir that is not 0700 (and then misses the compositor).
chmod 700 "$T/run"
for t in hyprctl omarchy omarchy-shell omarchy-theme-set omarchy-launch-editor omarchy-notification-send notify-send \
  omarchy-hyprland-monitor-resolution powerprofilesctl busctl pgrep owe brightnessctl pw-play; do
  # shellcheck disable=SC2016 # expanded by the stub
  printf '#!/bin/bash\necho "%s $*" >>"$STUB_LOG"\n[[ %s == omarchy && $1 == version ]] && echo 4.6.0\nexit 0\n' "$t" "$t" >"$STUB/$t"
done
cat >"$STUB/systemctl" <<'EOF'
#!/bin/bash
echo "systemctl $*" >>"$STUB_LOG"
[[ $* == *is-active* ]] && echo active
exit 0
EOF
# systemd-run --user --collect --quiet --unit=NAME -- CMD...: logged, then CMD
# runs detached with this sandbox's environment (the real one would run it in
# the real user manager, outside the sandbox).
cat >"$STUB/systemd-run" <<'EOF'
#!/bin/bash
echo "systemd-run $*" >>"$STUB_LOG"
while [[ $# -gt 0 && $1 != -- ]]; do shift; done; shift
setsid "$@" </dev/null >>"$STUB_LOG.units" 2>&1 &
exit 0
EOF
# The shell restart: only this harness's Quickshell, by the pid it recorded.
cat >"$STUB/omarchy-restart-shell" <<EOF
#!/bin/bash
echo "omarchy-restart-shell \$*" >>"\$STUB_LOG"
[[ -n \${SDV_TEST_QS_PID:-} && -n \${SDV_TEST_QS_DIR:-} ]] || { echo "restart stub: no harness session" >&2; exit 1; }
p=\$(cat "\$SDV_TEST_QS_PID")
if grep -qzF -- "\$SDV_TEST_QS_DIR" "/proc/\$p/cmdline" 2>/dev/null; then
  kill "\$p"; for _ in \$(seq 100); do kill -0 "\$p" 2>/dev/null || break; sleep 0.05; done
fi
SDV_TEST_OPEN=0 setsid "$QS" -p "\$SDV_TEST_QS_DIR" </dev/null >>"\$SDV_TEST_QS_LOG" 2>&1 &
echo \$! >"\$SDV_TEST_QS_PID"
for _ in \$(seq 150); do python3 "$T/ipc.py" "\$SDV_TEST_IPC" sandevistan-deck status >/dev/null 2>&1 && exit 0; sleep 0.1; done
exit 1
EOF
chmod +x "$STUB"/*
cat >"$T/ipc.py" <<'EOF'
import socket, sys
path, *fields = sys.argv[1:]
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM); s.settimeout(3); s.connect(path)
s.sendall(("\x1f".join(fields) + "\x1e").encode())
buf = b""
while not buf.endswith(b"\x1e"):
    chunk = s.recv(65536)
    if not chunk:
        break
    buf += chunk
reply = buf.decode(errors="replace")
if reply.startswith("OK\x1f") and reply.endswith("\x1e"):
    print(reply[3:-1]); sys.exit(0)
sys.exit(1)
EOF
SAFE=$T/safebin; mkdir -p "$SAFE"
for f in /usr/bin/*; do
  n=${f##*/}
  case $n in
    omarchy* | hypr* | owe | qs | quickshell | makoctl | notify-send | systemctl | systemd-* | busctl | loginctl | \
      pw-* | pipewire* | wpctl | paplay | pactl | brightnessctl | grim | sudo | doas | pkexec | su | udevadm | \
      powerprofilesctl | nmcli | bluetoothctl | uwsm* | gdbus | dbus-*) continue ;;
  esac
  ln -s "$f" "$SAFE/$n"
done
# sdvctl puts $OMARCHY_PATH/bin first on its PATH, so the sandbox gets its own
# Omarchy tree whose bin is the stubs. Shell, themes and defaults are read-only data.
OM=$T/omarchy; mkdir -p "$OM"; ln -s "$STUB" "$OM/bin"
for d in shell themes default; do [[ -e /usr/share/omarchy/$d ]] && ln -s "/usr/share/omarchy/$d" "$OM/$d"; done

H=$T/home
mkdir -p "$H/.config/hypr" "$H/.config/omarchy/themes" "$H/.local/state/omarchy/current"
printf -- '-- mine\n' >"$H/.config/hypr/hyprland.lua"; printf -- '-- my bindings\n' >"$H/.config/hypr/bindings.lua"
echo '{"plugins": [], "bar": {"layout": {"right": []}}}' >"$H/.config/omarchy/shell.json"
echo tokyo-night >"$H/.local/state/omarchy/current/theme.name"
sbx() { env -i HOME="$H" PATH="$STUB:$SAFE" STUB_LOG="$T/log" XDG_RUNTIME_DIR="$T/run" OMARCHY_PATH="$OM" TERM=dumb NO_COLOR=1 LANG=C.UTF-8 "$@"; }

# --- releases ---------------------------------------------------------------
copy_tree() { mkdir -p "$1"; cp -R "$SRC"/{bin,lib,plugin,share,system,systemd,hypr,themes,install.sh,uninstall.sh,VERSION,README.md} "$1/"; }
label() { echo "$2" >"$1/VERSION"; jq --arg v "$2" '.version = $v' "$SRC/plugin/manifest.json" >"$1/plugin/manifest.json"; }
BASE=$T/base; copy_tree "$BASE"; label "$BASE" 0.0.1
# One plugin file only the starting install has, so the update changes the
# plugin's file list and the installer restarts the shell, as a real update does.
echo 'import QtQuick; Item {}' >"$BASE/plugin/DeckHandoffBase.qml"
if [[ -z $FEED_IN ]]; then
  K=$T/relkey; ssh-keygen -q -t ed25519 -N '' -C test -f "$K" </dev/null
  printf 'sandevistan-release namespaces="sandevistan-release" %s\n' "$(cut -d' ' -f1-2 "$K.pub")" >"$BASE/share/release-signers"
  mkrel() { # mkrel VERSION [hook]: a release signed by the throwaway key, in a new feed
    local v=$1 d f; d=$(mktemp -d "$T/rel.XXXXXX"); f=$(mktemp -d "$T/feed.XXXXXX")
    copy_tree "$d/sandevistan-$v"; cp "$BASE/share/release-signers" "$d/sandevistan-$v/share/"; label "$d/sandevistan-$v" "$v"
    [[ -n ${2:-} ]] && "$2" "$d/sandevistan-$v"
    tar -C "$d" -czf "$f/sandevistan-$v.tar.gz" "sandevistan-$v"
    (cd "$f" && sha256sum "sandevistan-$v.tar.gz" >"sandevistan-$v.SHA256SUMS")
    ssh-keygen -Y sign -q -f "$K" -n sandevistan-release "$f/sandevistan-$v.SHA256SUMS" </dev/null
    local base=https://github.com/laszlo-ratesic/omarchy-sandevistan/releases
    jq -n --arg v "$v" --arg base "$base" --argjson a "$(stat -c %s "$f/sandevistan-$v.tar.gz")" \
      --argjson s "$(stat -c %s "$f/sandevistan-$v.SHA256SUMS")" --argjson g "$(stat -c %s "$f/sandevistan-$v.SHA256SUMS.sig")" \
      '[{tag_name: "v\($v)", draft: false, prerelease: false, body: "## Fixed\n- A test release.", html_url: "\($base)/tag/v\($v)",
         published_at: "2026-12-12T00:00:00Z", assets: [
          {name: "sandevistan-\($v).tar.gz", size: $a, browser_download_url: "\($base)/download/v\($v)/sandevistan-\($v).tar.gz"},
          {name: "sandevistan-\($v).SHA256SUMS", size: $s, browser_download_url: "\($base)/download/v\($v)/sandevistan-\($v).SHA256SUMS"},
          {name: "sandevistan-\($v).SHA256SUMS.sig", size: $g, browser_download_url: "\($base)/download/v\($v)/sandevistan-\($v).SHA256SUMS.sig"}]}]' \
      >"$f/releases.json"
    echo "$f"
  }
  # Plans like an installer, then fails halfway: the updater must put 0.0.1 back.
  breaks() { printf '#!/bin/bash\n[[ " $* " == *" --dry-run "* ]] && { echo "plan: nothing much"; exit 0; }\necho "installer: failing on purpose" >&2\nexit 1\n' >"$1/install.sh"; }
  FEED=$(mkrel 0.0.2); FEED_BAD=$(mkrel 0.0.3 breaks); WANT=0.0.2
  echo "deck update handoff: self-test (throwaway key), 0.0.1 → $WANT, then a failing 0.0.3"
else
  FEED=$FEED_IN; FEED_BAD=""
  [[ $FEED == github ]] && FEED="" # empty: the updater asks GitHub
  echo "deck update handoff: 0.0.1 → $WANT from ${FEED_IN/#github/GitHub (published release)}, trusted keys from this checkout's share/release-signers"
fi

sbx bash "$BASE/install.sh" --yes --no-bar --bind-deck "SUPER + F12" >"$T/out-install" 2>&1 || { cat "$T/out-install"; exit 1; }
printf '[general]\n# mine\nspeed = 1.4\n\n[stealth]\nname = "GHOST"\n' >"$H/.config/sandevistan/config.toml"
cp "$H/.config/sandevistan/config.toml" "$T/config-before"
sdv() { sbx env SDV_UPDATE_FEED="$FEED" "$H/.local/bin/sdvctl" "$@"; }

# --- the sandbox can't reach the real session ---------------------------------------------
resolved=$(sbx python3 -c "import sys, shutil; sys.path.insert(0, '$H/.local/share/sandevistan/lib'); from sdv import core; print(shutil.which('omarchy-restart-shell'), shutil.which('systemd-run'), shutil.which('hyprctl'), core.RUNTIME_DIR)")
read -r r_restart r_run r_hypr r_rt <<<"$resolved"
check "as sdvctl sees it, restart, systemd-run and hyprctl are the stubs" \
  "[[ \$(realpath '$r_restart') == '$STUB/omarchy-restart-shell' && \$(realpath '$r_run') == '$STUB/systemd-run' && \$(realpath '$r_hypr') == '$STUB/hyprctl' ]]"
check "a private runtime dir: the real shell's socket is out of reach" "[[ '$r_rt' == '$T/run' ]]"
((fail == 0)) || { echo "the sandbox is not isolated; stopping before anything runs" >&2; exit 1; }

# --- nested compositor --------------------------------------------------------
echo 'hl.config({ misc = { disable_hyprland_logo = true, disable_splash_rendering = true } })' >"$T/nested.lua"
wl_sockets() { local f; for f in "$XDG_RUNTIME_DIR"/wayland-[0-9]*; do if [[ -S $f ]]; then echo "${f##*/}"; fi; done | sort; }
hypr_sigs() { local f; for f in "$XDG_RUNTIME_DIR"/hypr/*; do if [[ -d $f ]]; then echo "${f##*/}"; fi; done | sort; }
before_sock=$(wl_sockets); before_sig=$(hypr_sigs)
Hyprland -c "$T/nested.lua" >"$T/hyprland.log" 2>&1 &
HYPR_PID=$!
SOCK="" SIG=""
for _ in $(seq 50); do
  sleep 0.2
  SOCK=$(comm -13 <(echo "$before_sock") <(wl_sockets) | head -1)
  SIG=$(comm -13 <(echo "$before_sig") <(hypr_sigs) | head -1)
  [[ -n $SOCK && -n $SIG ]] && break
done
[[ -n $SOCK && -n $SIG ]] || { echo "nested Hyprland did not start" >&2; exit 2; }
for _ in $(seq 50); do HYPRLAND_INSTANCE_SIGNATURE=$SIG hyprctl output create headless SDV-TEST >/dev/null 2>&1 && break; sleep 0.2; done
for _ in $(seq 50); do
  HYPRLAND_INSTANCE_SIGNATURE=$SIG hyprctl eval 'hl.monitor({ output = "SDV-TEST", mode = "1920x1080@60", position = "0x0", scale = 1.333333 })' >/dev/null
  sleep 0.2
  HYPRLAND_INSTANCE_SIGNATURE=$SIG hyprctl monitors -j | jq -e '.[] | select(.name == "SDV-TEST" and .width == 1920)' >/dev/null && break
done
# The private runtime dir reaches only the nested compositor.
ln -s "$XDG_RUNTIME_DIR/$SOCK" "$T/run/$SOCK"; mkdir -p "$T/run/hypr"; ln -s "$XDG_RUNTIME_DIR/hypr/$SIG" "$T/run/hypr/$SIG"
IPC=$T/run/omarchy-shell-$(printf '%s/shell\n%s' "$OM" "$SOCK" | md5sum | cut -c1-16).sock

mkdir -p "$T/qs"; ln -s "$SHELL_DIR/Commons" "$T/qs/Commons"; ln -s "$SHELL_DIR/Ui" "$T/qs/Ui"
ln -s "$H/.config/omarchy/plugins/sandevistan.core" "$T/qs/plugin"
cp "$SRC/tests/runtime/deck/handoff/shell.qml" "$T/qs/shell.qml"
qenv=(HOME="$H" PATH="$STUB:$SAFE" STUB_LOG="$T/log" XDG_RUNTIME_DIR="$T/run" OMARCHY_PATH="$OM" TERM=dumb NO_COLOR=1 LANG=C.UTF-8
  WAYLAND_DISPLAY="$SOCK" HYPRLAND_INSTANCE_SIGNATURE="$SIG" QT_QPA_PLATFORM=wayland SDV_TEST_SCREEN=SDV-TEST SDV_TEST_IPC="$IPC"
  SDV_TEST_QS_DIR="$T/qs" SDV_TEST_QS_PID="$T/qs.pid" SDV_TEST_QS_LOG="$T/qs.log")
launch() { # launch FEED: the harness shell, deck open, update feed FEED
  env -i "${qenv[@]}" SDV_UPDATE_FEED="$1" SDV_TEST_OPEN=1 setsid "$QS" -p "$T/qs" </dev/null >>"$T/qs.log" 2>&1 &
  echo $! >"$T/qs.pid"
}
ipc() { python3 "$T/ipc.py" "$IPC" "$@"; }
st() { ipc sdv-test state; }
state_is() { st | jq -e "$1" >/dev/null; }
shot() { # shot NAME: the deck, cropped, if SDV_SHOTS is set
  [[ -n ${SDV_SHOTS:-} ]] || return 0
  ipc sdv-test reveal >/dev/null 2>&1 || true; sleep 1.2
  WAYLAND_DISPLAY=$SOCK grim -o SDV-TEST "$T/full.png"
  if command -v magick >/dev/null; then
    local w h; w=$(magick identify -format %w "$T/full.png"); h=$(magick identify -format %h "$T/full.png")
    magick "$T/full.png" -gravity East -crop "$((w * 46 / 100))x$((h - 34))+0+34" +repage "$SDV_SHOTS/deck-handoff-$1.png"
  else cp "$T/full.png" "$SDV_SHOTS/deck-handoff-$1.png"; fi
}
versions() { sdv version --json | jq -r '.components | [.program, .cli, .plugin, .record, (.consistent | tostring)] | join(" ")'; }

# --- 1. the deck finds the update -----------------------------------------------
: >"$T/log"
launch "$FEED"
check "harness shell up, deck open" "until_ok 20 state_is '.open and .built and .shown'"
sleep 1.5
ipc sdv-test check >/dev/null
check "deck: $WANT available, installed 0.0.1" "until_ok 30 state_is '.check.available == true and .check.latest == \"$WANT\" and .check.installed == \"0.0.1\"'"
shot available
pid1=$(cat "$T/qs.pid")

# --- 2. Install: handoff, restart, reopen ------------------------------------------
reply=$(ipc sdv-test install 2>&1 || true)
check "deck: Install starts the update" "[[ '$reply' == 'installing $WANT' ]] || { echo \"    reply: $reply\"; false; }"
check "update: a transient unit, pinned to the version shown" "until_ok 10 grep -q -- '--unit=sandevistan-update-.* update --yes --version $WANT --notify --reopen' '$T/log'"
check "update finished: done" "until_ok 240 bash -c '[[ \$(jq -r .state \"$H/.local/state/sandevistan/update.json\" 2>/dev/null) == done ]]'"
check "the shell restarted once (the harness's own, by pid)" "[[ \$(grep -c '^omarchy-restart-shell' '$T/log') -eq 1 && \$(cat '$T/qs.pid') != '$pid1' ]] && ! kill -0 '$pid1' 2>/dev/null"
check "deck reopened by the update, on SYSTEM" "until_ok 30 state_is '.open and .built and .shown'"
check "deck shows: updated to $WANT, every version $WANT" "until_ok 20 state_is '.run.state == \"done\" and .run.to == \"$WANT\" and .program == \"$WANT\" and .caps == \"$WANT\"'"
shot "done"
check "every piece reports $WANT" "[[ \$(versions) == '$WANT $WANT $WANT $WANT true' ]]"
check "status: verified by signature and sha256" "jq -e '.verified.signature == \"sandevistan-release\" and (.verified.sha256 | test(\"^[0-9a-f]{64}$\"))' '$H/.local/state/sandevistan/update.json' >/dev/null"
check "config byte for byte, custom shortcut kept" "cmp -s '$T/config-before' '$H/.config/sandevistan/config.toml' && grep -q 'SUPER + F12' '$H/.config/hypr/bindings.lua'"
check "the new plugin is the one loaded (old-only file gone)" "[[ ! -e '$H/.config/omarchy/plugins/sandevistan.core/DeckHandoffBase.qml' ]] && [[ \$(jq -r .version '$T/qs/plugin/manifest.json') == '$WANT' ]]"

# --- 3. rollback ------------------------------------------------------------------
# From a terminal in the same session: the session's environment, so the
# shell restart reaches this harness's shell as the real one would.
: >"$T/log"; pid2=$(cat "$T/qs.pid")
env -i "${qenv[@]}" SDV_UPDATE_FEED="$FEED" "$H/.local/bin/sdvctl" update --rollback --yes >"$T/out-rollback" 2>&1 || true
check "rollback: back on 0.0.1, every piece agrees" "[[ \$(versions) == '0.0.1 0.0.1 0.0.1 0.0.1 true' ]] || { cat '$T/out-rollback'; false; }"
check "rollback: the shell restarted for the old plugin (a new process)" "[[ \$(grep -c '^omarchy-restart-shell' '$T/log') -eq 1 && \$(cat '$T/qs.pid') != '$pid2' ]] && ! kill -0 '$pid2' 2>/dev/null"
check "rollback: config and shortcut as they were" "cmp -s '$T/config-before' '$H/.config/sandevistan/config.toml' && grep -q 'SUPER + F12' '$H/.config/hypr/bindings.lua'"
ipc sandevistan-deck show system >/dev/null 2>&1 || true
check "deck after rollback: rolled back to 0.0.1 (not shown as a failure), every version 0.0.1" "until_ok 20 state_is '.run.state == \"reverted\" and .run.to == \"0.0.1\" and .program == \"0.0.1\" and .caps == \"0.0.1\"'"
shot rolledback

# --- 4. a failing install, from the deck: put back automatically ------------------------
if [[ -n $FEED_BAD ]]; then
  p=$(cat "$T/qs.pid"); grep -qzF -- "$T/qs" "/proc/$p/cmdline" && kill "$p"; sleep 0.5
  : >"$T/log"; launch "$FEED_BAD"
  until_ok 20 state_is '.open and .built and .shown' || true
  sleep 1.5; ipc sdv-test check >/dev/null
  check "deck: 0.0.3 available" "until_ok 30 state_is '.check.available == true and .check.latest == \"0.0.3\"'"
  ipc sdv-test install >/dev/null
  check "failing installer: rolled back automatically" "until_ok 240 bash -c '[[ \$(jq -r .state \"$H/.local/state/sandevistan/update.json\" 2>/dev/null) == rolled-back ]]'"
  check "deck shows the rollback" "until_ok 30 state_is '.run.state == \"rolled-back\" and .run.to == \"0.0.3\"'"
  shot failed
  check "still 0.0.1, every piece agrees, config kept" "[[ \$(sdv version --json | jq -r '.components | [.program, .cli, .plugin, .record, (.consistent | tostring)] | join(\" \")') == '0.0.1 0.0.1 0.0.1 0.0.1 true' ]] && cmp -s '$T/config-before' '$H/.config/sandevistan/config.toml'"
fi

grep -E 'ReferenceError|TypeError' "$T/qs.log" | sort -u | head -5 | sed 's/^/  qml: /' || true
echo "$pass passed, $fail failed"
((fail == 0))
