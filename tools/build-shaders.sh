#!/bin/bash
# Compile shaders/*.frag to plugin/shaders/*.frag.qsb with Qt's qsb.
# qsb comes from qt6-shadertools; if it isn't installed, QSB may point at one.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
QSB=${QSB:-$(command -v qsb || echo /usr/lib/qt6/bin/qsb)}
[[ -x $QSB ]] || { echo "qsb not found (install qt6-shadertools or set QSB=)" >&2; exit 1; }
for f in "$here"/shaders/*.frag; do
  out="$here/plugin/shaders/$(basename "$f").qsb"
  "$QSB" --glsl "100 es,120,150" --hlsl 50 --msl 12 -o "$out" "$f"
  echo "built $(basename "$out")"
done
