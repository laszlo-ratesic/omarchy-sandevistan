#!/bin/bash
# Screenshots of CONTROL DECK's SOFTWARE (update) section in each state, from
# fixtures, in a nested Hyprland at 1920x1080 x1.333. Touches nothing outside
# a temp dir; the running session, shell and install are never used.
#
#   tools/deck-screenshots.sh OUTDIR [STATE...]
#   states: notchecked available confirm progress done rolledback checkfailed
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT=$PWD
OUT=${1:?usage: tools/deck-screenshots.sh OUTDIR [STATE...]}; shift
mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
STATES=("$@"); ((${#STATES[@]})) || STATES=(notchecked available confirm progress "done" rolledback reverted checkfailed)
SHELL_DIR=${OMARCHY_SHELL_DIR:-/usr/share/omarchy/shell}
for c in Hyprland hyprctl qs grim magick; do command -v "$c" >/dev/null || { echo "needs $c" >&2; exit 77; }; done

T=$(mktemp -d); HYPR_PID=""
cleanup() { [[ -n $HYPR_PID ]] && kill "$HYPR_PID" 2>/dev/null && wait "$HYPR_PID" 2>/dev/null || true; rm -rf "$T"; }
trap cleanup EXIT

mkdir -p "$T/home/.local/bin" "$T/fx"
cp tests/runtime/deck/status-issue-1.json "$T/fx/"
jq --arg v "$(cat VERSION)" '.version = $v' tests/runtime/deck/caps-no-dgpu.json >"$T/fx/caps-no-dgpu.json"
env -i PATH="$PATH" HOME="$T/home" XDG_CONFIG_HOME="$T/x/c" XDG_STATE_HOME="$T/x/s" XDG_DATA_HOME="$T/x/d" \
  python3 -I -c 'import sys; sys.path.insert(0, sys.argv[1]); from sdv.cli import main; sys.exit(main(["config", "show", "--json"]))' \
  "$ROOT/lib" >"$T/fx/config.json"
REL=https://github.com/laszlo-ratesic/omarchy-sandevistan/releases
NOTES='# SANDEVISTAN v0.2.1\n\nA maintenance release.\n\n## Fixed\n- An example fix, as the notes on GitHub would describe it.\n\n## Upgrading\nsdvctl update, or CONTROL DECK → SYSTEM → Install.'
now=$(date +%s)
fixtures() { # fixtures STATE: version.json check.json status.json
  local s=$1 inst=0.2.0
  [[ $s == "done" ]] && inst=0.2.1
  printf '{"version":"%s","components":{"program":"%s","cli":"%s","plugin":"%s","record":"%s","consistent":true}}' $inst $inst $inst $inst $inst >"$T/fx/version.json"
  case $s in
    "done") printf '{"installed":"0.2.1","latest":"0.2.1","available":false,"signer":true,"keys":["SHA256:KUBdheBbeR88PElRaURJvmYsgyXTQaNzb1l2g3FlGVQ"],"checked":%s,"url":"%s/tag/v0.2.1","published":"2026-12-20T12:00:00Z","complete":true}' "$now" "$REL" ;;
    checkfailed) printf '{"error":{"code":"offline","message":"couldn'"'"'t reach GitHub (Temporary failure in name resolution); nothing was changed"}}' ;;
    *) printf '{"installed":"0.2.0","latest":"0.2.1","available":true,"signer":true,"keys":["SHA256:KUBdheBbeR88PElRaURJvmYsgyXTQaNzb1l2g3FlGVQ"],"checked":%s,"url":"%s/tag/v0.2.1","published":"2026-12-20T12:00:00Z","complete":true,"notes":"%s"}' "$now" "$REL" "$NOTES" ;;
  esac >"$T/fx/check.json"
  case $s in
    progress) printf '{"state":"verifying","from":"0.2.0","to":"0.2.1","url":"%s/tag/v0.2.1","message":"checking the signature and checksum","pid":1,"updated":%s}' "$REL" "$now" ;;
    "done") printf '{"state":"done","from":"0.2.0","to":"0.2.1","url":"%s/tag/v0.2.1","message":"updated to 0.2.1","verified":{"signature":"sandevistan-release","sha256":"3f1c9a0d5be27e4a8c61f0b9d2e7a4c5b8f1e0d9c2a7b6e5f4d3c2b1a0f9e8d7"},"finished":%s,"checked_versions":true}' "$REL" "$now" ;;
    rolledback) printf '{"state":"rolled-back","from":"0.2.0","to":"0.2.1","url":"%s/tag/v0.2.1","message":"the installer stopped with exit code 1. 0.2.0 was put back and works as before.","verified":{"signature":"sandevistan-release","sha256":"3f1c9a0d5be27e4a8c61f0b9d2e7a4c5b8f1e0d9c2a7b6e5f4d3c2b1a0f9e8d7"},"finished":%s}' "$REL" "$now" ;;
    reverted) printf '{"state":"reverted","from":"0.2.1","to":"0.2.0","message":"back on 0.2.0, as you asked; 0.2.1 was removed. `sdvctl update` offers the latest again.","finished":%s}' "$now" ;;
    *) echo '{"state":"none"}' ;;
  esac >"$T/fx/status.json"
}
cat >"$T/home/.local/bin/sdvctl" <<EOF
#!/bin/sh
case "\$*" in
  "status --json") cat "$T/fx/status-issue-1.json" ;;
  "capabilities --json") cat "$T/fx/caps-no-dgpu.json" ;;
  "config show --json") cat "$T/fx/config.json" ;;
  "version --json") cat "$T/fx/version.json" ;;
  "update --check --json") sleep 0.3; cat "$T/fx/check.json" ;;
  "update --status --json") cat "$T/fx/status.json" ;;
  "doctor --json") echo '{"version":"0.2.0","ok":true,"checks":[{"group":"integration","status":"ok","label":"CONTROL DECK in the shell","detail":"","help":""}]}' ;;
  *) echo '[]' ;;
esac
EOF
chmod +x "$T/home/.local/bin/sdvctl"
mkdir -p "$T/qs"; ln -s "$SHELL_DIR/Commons" "$T/qs/Commons"; ln -s "$SHELL_DIR/Ui" "$T/qs/Ui"
cp -R plugin "$T/qs/plugin"; cp tests/runtime/deck/screens/shell.qml "$T/qs/shell.qml"

echo 'hl.config({ misc = { disable_hyprland_logo = true, disable_splash_rendering = true } })' >"$T/nested.lua"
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
[[ -n $SOCK && -n $SIG ]] || { echo "nested Hyprland did not start" >&2; exit 2; }
export HYPRLAND_INSTANCE_SIGNATURE=$SIG
for _ in $(seq 50); do hyprctl monitors -j >/dev/null 2>&1 && hyprctl output create headless SDV-TEST >/dev/null 2>&1 && break; sleep 0.2; done
for _ in $(seq 50); do
  hyprctl eval 'hl.monitor({ output = "SDV-TEST", mode = "1920x1080@60", position = "0x0", scale = 1.333333 })' >/dev/null
  sleep 0.2
  hyprctl monitors -j | jq -e '.[] | select(.name == "SDV-TEST" and .width == 1920)' >/dev/null && break
done
for s in "${STATES[@]}"; do
  fixtures "$s"
  WAYLAND_DISPLAY=$SOCK SDV_TEST_SCREEN=SDV-TEST SDV_SHOT=$s HOME="$T/home" XDG_CONFIG_HOME="$T/home/.config" XDG_STATE_HOME="$T/home/.local/state" \
    timeout 20 qs -p "$T/qs" >"$T/qs-$s.log" 2>&1 &
  qp=$!
  for _ in $(seq 100); do grep -q 'SDV-SHOT: ready' "$T/qs-$s.log" && break; sleep 0.1; done
  WAYLAND_DISPLAY=$SOCK grim -o SDV-TEST "$T/full-$s.png"
  wait $qp || true
  # The deck is the right-hand panel: crop to it.
  w=$(magick identify -format %w "$T/full-$s.png"); h=$(magick identify -format %h "$T/full-$s.png")
  magick "$T/full-$s.png" -gravity East -crop "$((w * 46 / 100))x$((h - 34))+0+34" +repage "$OUT/deck-update-$s.png"
  grep -E 'SDV-SHOT: arranged|ReferenceError|TypeError|Error' "$T/qs-$s.log" | sed "s/^/  $s: /" | head -3 || true
  echo "$OUT/deck-update-$s.png"
done
