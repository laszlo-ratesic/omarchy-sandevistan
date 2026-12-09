#!/bin/bash
# Rebuild a bundled theme's backgrounds from openly licensed sources.
#
#   tools/make-backgrounds.sh sandevistan|stealth [--stills-only] [--cache DIR] [--out DIR]
#
# Downloads each source listed in tools/backgrounds/<theme>.json (once, into
# the cache), verifies its SHA-1, crops to 16:10 and grades it. For themes
# with "hud": true it burns in the SANDEVISTAN HUD mark, and with
# "loops": true it renders a 12 s seamless loop for each still.
# Text is set in Noto Sans Mono CJK JP and JetBrains Mono (both SIL OFL 1.1).
# Needs: curl jq magick ffmpeg sha1sum, and those two fonts.
set -euo pipefail
cd "$(dirname "$0")/.."
THEME=${1:?usage: make-backgrounds.sh sandevistan|stealth [options]}; shift
SRC=tools/backgrounds/$THEME.json
[ -f "$SRC" ] || { echo "no $SRC" >&2; exit 2; }
OUT=themes/$THEME/backgrounds
CACHE=${XDG_CACHE_HOME:-$HOME/.cache}/sandevistan-sources
STILLS_ONLY=0
while [ $# -gt 0 ]; do case $1 in
  --stills-only) STILLS_ONLY=1 ;;
  --cache) CACHE=$2; shift ;;
  --out) OUT=$2; shift ;;
  *) echo "unknown option $1" >&2; exit 2 ;;
esac; shift; done
for t in curl jq magick ffmpeg sha1sum fc-match; do command -v $t >/dev/null || { echo "missing: $t" >&2; exit 1; }; done
CJK=$(fc-match -f '%{file}' 'Noto Sans Mono CJK JP:bold')
LAT=$(fc-match -f '%{file}' 'JetBrains Mono:bold')
case "$CJK" in *CJK*) ;; *) echo "Noto Sans Mono CJK JP not found (noto-fonts-cjk)" >&2; exit 1 ;; esac
case "$LAT" in *JetBrains*) ;; *) echo "JetBrains Mono not found" >&2; exit 1 ;; esac
W=3200 H=2000           # stills (16:10)
LW=2560 LH=1600         # loops
HUD=$(jq -r '.hud' "$SRC") LOOPS=$(jq -r '.loops' "$SRC")
[ "$LOOPS" = true ] || STILLS_ONLY=1
mkdir -p "$CACHE" "$OUT"
B=$(mktemp -d); trap 'rm -rf "$B"' EXIT

# ── HUD mark: barcode, katakana, kanji tagline, Latin status line, soft glow
bars=""; x=0; for w in 3 1 2 1 3 2 1 1 2 3 1 2 1 3; do bars+="rectangle $x,0 $((x+w*4-1)),63 "; x=$((x+w*4+8)); done
magick -size ${x}x64 xc:none -fill '#ff4d00' -draw "$bars" "$B/bar.png"
magick -size ${W}x${H} xc:none \
  "$B/bar.png" -gravity SouthWest -geometry +96+300 -composite \
  -font "$CJK" -fill '#ff2d2d' -stroke '#ff2d2d' -strokewidth 2 -pointsize 88 -annotate +92+180 'サンデヴィスタン' \
  -fill '#ff4d00' -stroke '#ff4d00' -strokewidth 1 -pointsize 40 -annotate +96+110 '神経接続  //  覚醒  //  加速' \
  -font "$LAT" -stroke none -fill '#ffb627' -pointsize 28 -kerning 4 -annotate +96+60 'SANDEVISTAN // NEURAL LINK ESTABLISHED' \
  "$B/text.png"
magick "$B/text.png" \( +clone -blur 0x14 -channel A -evaluate multiply 1.6 +channel \) +swap -compose over -composite \
  -channel A -evaluate multiply 0.6 +channel "$B/hud.png"
# loop layers: faint scanlines and a slow orange sweep band
magick -size ${LW}x4 xc:none -fill 'rgba(0,0,0,0.18)' -draw "rectangle 0,0 $((LW-1)),0" -write mpr:l +delete -size ${LW}x${LH} tile:mpr:l "$B/scan.png"
magick -size 220x${LW} gradient:'rgba(255,77,0,0)-rgba(255,77,0,0.10)' \( -size 220x${LW} gradient:'rgba(255,77,0,0.10)-rgba(255,77,0,0)' \) +append -rotate 90 -resize ${LW}x220! "$B/band.png"

n=$(jq '.images|length' "$SRC")
for i in $(seq 0 $((n-1))); do
  get() { jq -r ".images[$i].$1" "$SRC"; }
  out=$(get out) url=$(get url) sum=$(get sha1) grav=$(get gravity)
  sat=$(get grade.saturation) tint=$(get grade.tint) tstr=$(get grade.tint_strength)
  lvl=$(jq -r ".images[$i].grade.level // \"3%,100%,0.92\"" "$SRC")
  bri=$(jq -r ".images[$i].grade.brightness // 100" "$SRC")
  raw="$CACHE/$out.${url##*.}"
  if [ ! -s "$raw" ] || [ "$(sha1sum < "$raw" | cut -c1-40)" != "$sum" ]; then
    echo "fetch  $out"
    curl -fsSL -A "sandevistan-asset-build/1.0" -o "$raw.part" "$url"
    mv "$raw.part" "$raw"
  fi
  [ "$(sha1sum < "$raw" | cut -c1-40)" = "$sum" ] || { echo "checksum mismatch: $out" >&2; exit 1; }
  # crop to 16:10, then the Sandevistan grade (per image, from the JSON):
  # deeper blacks, violet-shifted shadows, more saturation, gentle vignette
  magick "$raw" -auto-orient -resize ${W}x${H}^ -gravity "$grav" -extent ${W}x${H} +repage \
    -modulate "$bri,$sat,100" -level "$lvl" \
    \( +clone -fill "$tint" -colorize 100 \) -compose softlight -define "compose:args=$tstr" -composite \
    \( -size ${W}x${H} radial-gradient:'#ffffff'-'#202028' \) -compose multiply -composite \
    "$B/$out-clean.png"
  if [ "$HUD" = true ]; then
    magick "$B/$out-clean.png" "$B/hud.png" -compose over -composite -strip -quality 90 -sampling-factor 4:2:0 "$OUT/$out.jpg"
  else
    magick "$B/$out-clean.png" -strip -quality 90 -sampling-factor 4:2:0 "$OUT/$out.jpg"
  fi
  echo "still  $OUT/$out.jpg"
done

[ $STILLS_ONLY = 1 ] && exit 0
mkdir -p "$OUT/loops"

loop() {  # loop <clean.png> <out.mp4> <glitch1> <glitch2>
  local IN=$1 O=$2 G1=$3 G2=$4 D=12
  ffmpeg -y -v error -loop 1 -framerate 24 -t $D -i "$IN" -i "$B/hud.png" -i "$B/scan.png" -loop 1 -framerate 24 -t $D -i "$B/band.png" -filter_complex "
[0]scale=$((LW+64)):$((LH+40)),format=rgb24,crop=$LW:$LH:x='32+30*sin(2*PI*t/$D)':y='20+18*sin(4*PI*t/$D)'[bg];
[1]scale=${LW}:${LH}[hud];
[bg][hud]overlay=0:0[a];
[a]eq=brightness='0.010*sin(2*PI*t*2/$D)+0.006*sin(2*PI*t*7/$D)-0.045*between(mod(t,$D),$G1+0.04,$G1+0.12)-0.03*between(mod(t,$D),$G2+1.9,$G2+1.95)':eval=frame[b];
[b][3]overlay=x=0:y='mod(t,$D)/$D*(H+h)-h':eval=frame[c];
[c][2]overlay=0:0,format=rgb24[d];
[d]rgbashift=rh=-14:bh=14:gv=3:enable='between(mod(t,$D),$G1,$G1+0.125)',
   rgbashift=rh=10:bh=-10:rv=-4:enable='between(mod(t,$D),$G2,$G2+0.084)',
   format=yuv420p[v]" -map "[v]" -t $D -r 24 -c:v libx264 -preset slow -crf 26 -maxrate 3M -bufsize 6M \
    -tune film -movflags +faststart -map_metadata -1 "$O"
}
for i in $(seq 0 $((n-1))); do
  out=$(jq -r ".images[$i].out" "$SRC")
  g1=$(jq -r ".images[$i].glitch[0]" "$SRC") g2=$(jq -r ".images[$i].glitch[1]" "$SRC")
  loop "$B/$out-clean.png" "$OUT/loops/$out.mp4" "$g1" "$g2" &
done
wait
ls -la "$OUT" "$OUT/loops"
