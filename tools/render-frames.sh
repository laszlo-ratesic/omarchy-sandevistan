#!/bin/bash
# Render transition frames for inspection: render-frames.sh MODE OLD NEW OUTDIR "p,c,r,t;..."
# Opens a short-lived floating window (no focus), the way `omarchy agent look` does,
# because ShaderEffect needs a GPU-backed scene graph.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
mode=$1 old=$2 new=$3 out=$4 frames=$5
[[ $mode =~ ^(sandevistan|stealth)$ ]] || { echo "MODE must be sandevistan or stealth" >&2; exit 2; }
[[ -n $out && ! -e $out ]] || { echo "OUTDIR must be a new directory (nothing is ever cleared)" >&2; exit 2; }
mkdir -p "$out"
log="$out/render-$mode.log"
cmd="export MODE=$mode OLD=${old@Q} NEW=${new@Q} OUT=${out@Q} FRAMES=${frames@Q}; exec timeout 25 qs -p ${here@Q}/render --no-color >${log@Q} 2>&1"
hyprctl dispatch "hl.dsp.exec_cmd($(jq -Rn --arg c "bash -c ${cmd@Q}" '$c'), { float = true, no_initial_focus = true })" >/dev/null
n=$(awk -F';' '{print NF}' <<<"$frames")
for _ in $(seq 1 60); do
  [[ $(ls "$out/$mode"-*.png 2>/dev/null | wc -l) -ge $n ]] && break
  sleep 0.5
done
sleep 0.3
grep -E "ERROR|WARN.*(qml|shader)|caused" "$log" || true
ls "$out/$mode"-*.png | wc -l
