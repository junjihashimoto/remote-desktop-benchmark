#!/usr/bin/env bash
# One repetition of every method at every size and clip rate, methods in turn
# (so the three repetitions are interleaved in time, not one method's runs
# bunched together). 20 s measured after 5 s warm-up for every client.
# Usage: run-all.sh REP [METHODS] [OUTDIR]
#   METHODS default "aether vnc shadow weston" (also: aether-video, xrdp, grd, voxl)
#   OUTDIR  default ../results/raw
set -uo pipefail
D=$(cd "$(dirname "$0")" && pwd)
REP=$1; METHODS=${2:-aether vnc shadow weston}
OUT=${3:-$D/../results/raw}
RUNS="640x480:30 640x480:60 1280x720:30 1280x720:60 1920x1080:30 1920x1080:60"
mkdir -p "$OUT"
echo "rep $REP start $(date -u +%FT%TZ) load $(cut -d' ' -f1-3 /proc/loadavg)" >> "$OUT/runs.log"
for M in $METHODS; do
  echo "$M rep $REP start $(date -u +%T) load $(cut -d' ' -f1 /proc/loadavg)" >> "$OUT/runs.log"
  case $M in
    aether) bash "$D/run-aether.sh" "$OUT" "$RUNS" "$REP" auto 20 ;;
    aether-video) bash "$D/run-aether.sh" "$OUT" "$RUNS" "$REP" video 20 ;;
    vnc) bash "$D/run-vnc.sh" "$OUT" "$RUNS" "$REP" "rfb-raw rfb-zrle vncviewer" 20 5 ;;
    shadow) bash "$D/run-rdp.sh" "$OUT" "$RUNS" "$REP" shadow "gfx-avc420 gfx-rfx legacy" 20 5 ;;
    weston) bash "$D/run-rdp.sh" "$OUT" "$RUNS" "$REP" weston "rfx legacy" 20 5 ;;
    xrdp) bash "$D/run-xrdp.sh" "$OUT" "$RUNS" "$REP" "gfx-rfx legacy" 20 5 ;;
    grd) bash "$D/run-grd.sh" "$OUT" mutter "$RUNS" "$REP" measure 20 5 ;;
    voxl) bash "$D/run-voxl.sh" "$OUT" "$RUNS" "$REP" 20 5 ;;
  esac
done
echo "rep $REP end $(date -u +%FT%TZ) load $(cut -d' ' -f1-3 /proc/loadavg)" >> "$OUT/runs.log"
