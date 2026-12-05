#!/usr/bin/env bash
# voxl (H.264/x264 over one WebSocket, WebCodecs in the browser) on an Xvfb
# (:124) at the size, with -shmem as voxl's README recommends. voxl defaults
# (preset ultrafast, CRF 24, 60 fps cap, adaptive bitrate 2-30 Mbit/s, no
# resize), listening on 127.0.0.1:20506 only, audio and clipboard off.
# Login: a throwaway random password per invocation (VOXL_PASSWORD), given on
# the page URL as voxl's sign-in link does; it is passed to voxl and
# voxl-probe.mjs in the environment and never written to a file.
# mpv plays the clip full-screen on the Xvfb (X11, software). Client: voxl's
# own page in headless Chromium, viewport W x H, measured by voxl-probe.mjs.
# One Xvfb + voxl + Chromium per size; mpv restarts for each clip rate.
#   VOXL_BIN  path to the voxl executable (required)
#   CHROMIUM  Chromium executable (default: chromium from PATH)
# Tools from PATH: Xvfb, mpv, node, python3, ss, curl.
# Usage: run-voxl.sh OUTDIR "640x480:30 640x480:60 ..." REPS [SECS] [WARM]
#   REPS: rep numbers, e.g. "1 2 3" or "2"
set -uo pipefail
D=$(cd "$(dirname "$0")" && pwd)
. "$D/common.sh"
OUT=$1; RUNS=$2; REPS=${3:-1}; SECS=${4:-20}; WARM=${5:-5}
VOXL=${VOXL_BIN:?set VOXL_BIN to the voxl executable}
CHROMIUM=${CHROMIUM:-chromium}
PY=$(command -v python3)
SD=:124; PORT=20506; DEVTOOLS=20507
H0=$WORK/voxl
mkdir -p "$OUT" "$H0/home" "$H0/xdg"; chmod 700 "$H0" "$H0/xdg"
PIDS=()
cleanup() { for p in "${PIDS[@]}"; do kill "$p" 2>/dev/null || true; done; sleep 0.5; }
trap cleanup EXIT
retry() { for _ in $(seq 1 100); do if eval "$1" >/dev/null 2>&1; then return 0; fi; sleep 0.1; done; return 1; }

# voxl and voxl-probe.mjs both read the password from the environment; the
# probe adds it to the page URL itself, so it is not in any argv
VOXL_PASSWORD=$(od -An -tx1 -N16 /dev/urandom | tr -d ' \n')
export VOXL_PASSWORD
URL="http://127.0.0.1:$PORT/"
"$VOXL" --version > "$OUT/versions-voxl.txt" 2>&1 || true
"$CHROMIUM" --version >> "$OUT/versions-voxl.txt" 2>/dev/null || true

for rep in $REPS; do
  # group runs by size: one Xvfb + voxl per size
  for S in $(for R in $RUNS; do echo "${R%:*}"; done | awk '!s[$0]++'); do
    W=${S%x*}; H=${S#*x}
    Xvfb $SD -screen 0 "${S}x24" -shmem -nolisten tcp > "$H0/xvfb.log" 2>&1 & XP=$!; PIDS+=($XP)
    sleep 1
    HOME=$H0/home XDG_RUNTIME_DIR=$H0/xdg DISPLAY=$SD "$VOXL" --addr=127.0.0.1 --port=$PORT \
      --audio-enabled=false --enable-clipboard=false --files-root="$H0/home" > "$H0/voxl-$S.log" 2>&1 & VP=$!; PIDS+=($VP)
    retry "curl -sf http://127.0.0.1:$PORT/healthz" || { echo "voxl did not start ($S)"; tail -5 "$H0/voxl-$S.log"; }
    rm -rf "$H0/chrome"
    XDG_RUNTIME_DIR=$H0/xdg "$CHROMIUM" --headless=new --no-sandbox \
      --user-data-dir="$H0/chrome" --window-size="$W,$H" --remote-debugging-address=127.0.0.1 \
      --remote-debugging-port=$DEVTOOLS --autoplay-policy=no-user-gesture-required about:blank > "$H0/chrome.log" 2>&1 & HP=$!; PIDS+=($HP)
    sleep 2
    for R in $RUNS; do
      [ "${R%:*}" = "$S" ] || continue
      F=${R#*:}
      DISPLAY=$SD mpv --no-config --fs --no-audio --vo=x11 --hwdec=no --loop-file=inf \
        --osd-level=0 --no-keepaspect --geometry="$S+0+0" --no-border "$CLIPS/clip-$S-$F.avi" > "$H0/mpv.log" 2>&1 & MP=$!
      sleep 2
      NAME=voxl-default-$S-$F-r$rep
      SARGS="[\"$PY\", \"$D/sampler.py\", \"$PORT\", \"server:=$XP,$VP\", \"client=$HP\", \"player=$MP\"]"
      node "$D/voxl-probe.mjs" $DEVTOOLS "$URL" "$W" "$H" "$F" "$SECS" "$WARM" "$SARGS" \
        > "$OUT/$NAME.json" || true
      echo "$NAME $(head -c 600 "$OUT/$NAME.json")"
      echo "$(date -u +%T) $NAME load $(cut -d' ' -f1-3 /proc/loadavg)" >> "$OUT/runs.log"
      kill $MP 2>/dev/null; wait $MP 2>/dev/null
      sleep 1
    done
    kill $HP $VP 2>/dev/null; wait $HP $VP 2>/dev/null
    kill $XP 2>/dev/null; wait $XP 2>/dev/null
    PIDS=()
    sleep 2
  done
done
# encoder settings from voxl's logs (file names only; no line with the login)
(cd "$H0" && grep -i "x264\|encoder\|thread\|scale\|warn\|error" voxl-*.log) | grep -v -i token | head -40 > "$OUT/voxl-log-notes.txt" || true
