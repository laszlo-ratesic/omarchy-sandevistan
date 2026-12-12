#!/bin/bash
# Runtime regression test for issue #1: CONTROL DECK must stay open after it
# opens. It needs a live Wayland session with Hyprland and Quickshell, so CI
# does not run it; run it by hand before a release:
#
#   tests/deck-focus-grab.sh            # the plugin in this checkout
#   tests/deck-focus-grab.sh PLUGIN_DIR # another copy of the plugin
#
# Isolation: it starts its own nested Hyprland with one headless 1920x1080
# output at x1.333 (the reporter's panel), runs its own Quickshell instance with
# only the deck in it, and gives that instance a throwaway HOME whose sdvctl
# only prints fixtures. The running desktop, shell, monitors, SANDEVISTAN
# install, config and state are never touched. Everything is removed on exit.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT=$PWD
PLUGIN=${1:-$ROOT/plugin}
SHELL_DIR=${OMARCHY_SHELL_DIR:-/usr/share/omarchy/shell}

skip() { echo "SKIP: $*"; exit 77; }
command -v Hyprland >/dev/null || skip "Hyprland not installed"
command -v hyprctl >/dev/null || skip "hyprctl not installed"
command -v qs >/dev/null || skip "Quickshell (qs) not installed"
[[ -n ${WAYLAND_DISPLAY:-} && -n ${XDG_RUNTIME_DIR:-} ]] || skip "needs a running Wayland session"
[[ -d $SHELL_DIR/Commons && -d $SHELL_DIR/Ui ]] || skip "Omarchy shell modules not found in $SHELL_DIR"
[[ -f $PLUGIN/Deck.qml ]] || { echo "no Deck.qml in $PLUGIN" >&2; exit 2; }

T=$(mktemp -d)
HYPR_PID=""
cleanup() {
  [[ -n $HYPR_PID ]] && kill "$HYPR_PID" 2>/dev/null && wait "$HYPR_PID" 2>/dev/null || true
  [[ -n ${T:-} && -d $T && $T == "${TMPDIR:-/tmp}"/tmp.* ]] && rm -rf -- "$T"
}
trap cleanup EXIT

# --- a throwaway HOME whose sdvctl only prints fixtures
mkdir -p "$T/home/.local/bin" "$T/fixtures"
cp tests/runtime/deck/status-issue-1.json tests/runtime/deck/caps-no-dgpu.json "$T/fixtures/"
env -i PATH="$PATH" HOME="$T/home" XDG_CONFIG_HOME="$T/x/c" XDG_STATE_HOME="$T/x/s" XDG_DATA_HOME="$T/x/d" \
  python3 -I -c 'import sys; sys.path.insert(0, sys.argv[1]); from sdv.cli import main; sys.exit(main(["config", "show", "--json"]))' \
  "$ROOT/lib" >"$T/fixtures/config.json"
cat >"$T/home/.local/bin/sdvctl" <<EOF
#!/bin/sh
case "\$1 \$2" in
  "status --json") cat "$T/fixtures/status-issue-1.json" ;;
  "capabilities --json") cat "$T/fixtures/caps-no-dgpu.json" ;;
  "config show") cat "$T/fixtures/config.json" ;;
  "themes --json") echo '[]' ;;
  *) echo '{}' ;;
esac
EOF
chmod +x "$T/home/.local/bin/sdvctl"

# --- the Quickshell config: the shell's modules, the plugin under test, the harness
mkdir -p "$T/qs"
ln -s "$SHELL_DIR/Commons" "$T/qs/Commons"
ln -s "$SHELL_DIR/Ui" "$T/qs/Ui"
cp -R "$PLUGIN" "$T/qs/plugin"
cp tests/runtime/deck/shell.qml "$T/qs/shell.qml"

# --- a nested Hyprland of our own, with a headless output shaped like the reporter's
cat >"$T/nested.lua" <<'EOF'
hl.config({ misc = { disable_hyprland_logo = true, disable_splash_rendering = true } })
EOF
# Wayland sockets in the runtime dir (the .lock files beside them aren't sockets).
wl_sockets() {
  local f
  for f in "$XDG_RUNTIME_DIR"/wayland-[0-9]*; do
    if [[ -S $f ]]; then echo "${f##*/}"; fi
  done | sort
}
before_sock=$(wl_sockets)
before_sig=$(ls "$XDG_RUNTIME_DIR/hypr" 2>/dev/null | sort || true)
Hyprland -c "$T/nested.lua" >"$T/hyprland.log" 2>&1 &
HYPR_PID=$!
SOCK="" SIG=""
for _ in $(seq 50); do
  sleep 0.2
  SOCK=$(comm -13 <(echo "$before_sock") <(wl_sockets) | head -1)
  SIG=$(comm -13 <(echo "$before_sig") <(ls "$XDG_RUNTIME_DIR/hypr" 2>/dev/null | sort) | head -1)
  [[ -n $SOCK && -n $SIG ]] && break
done
[[ -n $SOCK && -n $SIG ]] || { echo "nested Hyprland did not start" >&2; tail -5 "$T/hyprland.log" >&2; exit 2; }
export HYPRLAND_INSTANCE_SIGNATURE=$SIG
# Its socket can exist before it answers: wait for an answer, then add the output.
ready=""
for _ in $(seq 50); do
  if hyprctl monitors -j >/dev/null 2>&1 && hyprctl output create headless SDV-TEST >/dev/null 2>&1; then ready=yes; break; fi
  sleep 0.2
done
[[ -n $ready ]] || { echo "setup: nested Hyprland never answered" >&2; exit 2; }
# The monitor rule lands asynchronously: wait until the output really has it.
shaped=""
for _ in $(seq 50); do
  hyprctl eval 'hl.monitor({ output = "SDV-TEST", mode = "1920x1080@60", position = "0x0", scale = 1.333333 })' >/dev/null
  sleep 0.2
  shaped=$(hyprctl monitors -j | python3 -c 'import json,sys; m=[o for o in json.load(sys.stdin) if o["name"]=="SDV-TEST"]; print("yes" if m and m[0]["width"]==1920 and abs(m[0]["scale"]-4/3)<0.01 else "")')
  [[ -n $shaped ]] && break
done
[[ -n $shaped ]] || { echo "could not shape the test output to 1920x1080 x1.333" >&2; exit 2; }

# --- open the deck and see whether it stays
WAYLAND_DISPLAY=$SOCK SDV_TEST_SCREEN=SDV-TEST HOME="$T/home" XDG_CONFIG_HOME="$T/home/.config" XDG_STATE_HOME="$T/home/.local/state" \
  timeout 25 qs -p "$T/qs" >"$T/qs.log" 2>&1 || true
sed 's/\x1b\[[0-9;]*m//g' "$T/qs.log" | grep -E 'SDV-TEST|sandevistan:|ERROR|TypeError|ReferenceError' | sed 's/^ *//' || true

if ! grep -q 'deck built on SDV-TEST 1440x810' "$T/qs.log"; then
  echo "ERROR: the deck did not open on the 1920x1080 x1.333 test output" >&2
  exit 2
fi
if grep -q 'SDV-TEST: RESULT stayed open in every phase' "$T/qs.log"; then
  echo "PASS: CONTROL DECK stayed open, and reopened mid-exit (1920x1080 x1.333, no dGPU)"
  exit 0
fi
echo "FAIL: CONTROL DECK did not stay open (issue #1)" >&2
exit 1
