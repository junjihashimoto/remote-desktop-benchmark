#!/usr/bin/env bash
# Test clips: a mandelbrot zoom (every pixel moves every frame) with a frame-number
# bar code at the top (cells scaled by W/1280: a black strip 64*W/1280 px high,
# 16 cells 80*W/1280 wide; cell 0 white, cell 1 black, cells 2..15 = bits 0..13
# of the frame number).
# Encoded as MPEG-4 Part 2 (-c:v mpeg4, -q:v 4), 30 s, no audio.
# Usage: make-clips.sh [OUTDIR] ["640x480 1280x720 1920x1080"] ["30 60"]
#   OUTDIR defaults to ../clips (where the run-*.sh scripts look)
set -euo pipefail
D=$(cd "$(dirname "$0")" && pwd)
OUT=${1:-$D/../clips}
SIZES=${2:-640x480 1280x720 1920x1080}
RATES=${3:-30 60}
SECS=30
mkdir -p "$OUT"
for S in $SIZES; do
  W=${S%x*}; H=${S#*x}
  for FPS in $RATES; do
    C=$OUT/clip-${W}x${H}-${FPS}.avi
    [ -f "$C" ] && continue
    F="mandelbrot=size=${W}x${H}:rate=$FPS:start_x=-0.743643887037151:start_y=0.131825904205330"
    F="$F:start_scale=3:end_scale=0.003:end_pts=$(( SECS * FPS )):maxiter=600:outer=normalized_iteration_count:inner=mincol"
    F="$F,trim=duration=$SECS,format=yuv420p,hue=h=t*12"
    cell() { echo $(( $1 * W / 1280 )); }
    F="$F,drawbox=x=0:y=0:w=$W:h=$(cell 64):color=black:t=fill"
    F="$F,drawbox=x=$(cell 8):y=$(cell 8):w=$(cell 64):h=$(cell 48):color=white:t=fill"
    for b in $(seq 0 13); do
      F="$F,drawbox=x=$(cell $(( (b + 2) * 80 + 8 ))):y=$(cell 8):w=$(cell 64):h=$(cell 48):color=white:t=fill:enable='eq(mod(floor(n/$((1 << b))),2),1)'"
    done
    ffmpeg -hide_banner -loglevel error -y -f lavfi -i "$F" -an \
      -c:v mpeg4 -q:v 4 -g "$FPS" -pix_fmt yuv420p -threads 8 "$C.tmp.avi"
    mv "$C.tmp.avi" "$C"
    echo "made $C"
  done
done
