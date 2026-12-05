#!/usr/bin/env bash
# aether: its own daemon + compositor (scratch AETHER_HOME, ports 20400-20402,
# loopback only), mpv playing the clip full-screen in the compositor, the
# desktop page in headless Chromium as the client (aether-probe.mjs).
#
# aether is not public yet. This script needs an aether build and is included
# only to document how the aether numbers were measured. It contains no aether
# code; it drives the aether binary given in AETHER_BIN:
#   AETHER_BIN     path to the aether executable (required; it serves its own
#                  web client, so nothing else from aether is needed)
#   AETHER_LIBVPX  path to libvpx.so, passed through to aether (optional)
#   CHROMIUM       Chromium executable (default: chromium from PATH)
#
# Usage: run-aether.sh OUTDIR "640x480:30 1280x720:60 ..." REPS [MODE] [SECS]
#   REPS: rep numbers, e.g. "1 2 3" or "2"
#   MODE: aether stream mode (auto = default, video, ...)
set -euo pipefail
D=$(cd "$(dirname "$0")" && pwd)
. "$D/common.sh"
OUT=$1; RUNS=$2; REPS=${3:-1}; MODE=${4:-auto}
SECS=${5:-20}
BIN=${AETHER_BIN:?set AETHER_BIN to the aether executable}
CHROMIUM=${CHROMIUM:-chromium}
MPV=$(command -v mpv)
PY=$(command -v python3)
mkdir -p "$OUT"
# short path: the Wayland socket lives under it (sun_path is 108 bytes)
export AETHER_HOME=${AETHER_HOME:-${TMPDIR:-/tmp}/rdbench-aether}
rm -rf "$AETHER_HOME"; mkdir -p "$AETHER_HOME/home"
export AETHER_PORT=20400
SPORT=20401; DEVTOOLS=20402
[ -n "${AETHER_LIBVPX:-}" ] && export AETHER_LIBVPX
PIDS=()
cleanup() { for p in "${PIDS[@]}"; do kill "$p" 2>/dev/null || true; done; pkill -f "$AETHER_HOME" 2>/dev/null || true; sleep 0.5; }
trap cleanup EXIT
retry() { for _ in $(seq 1 100); do if eval "$1" >/dev/null 2>&1; then return 0; fi; sleep 0.1; done; return 1; }

# one aether "app" per clip: mpv full-screen on the compositor's Wayland socket
ENV="\"env\", \"-i\", \"HOME=$AETHER_HOME/home\", \"LANG=C.UTF-8\", \"PATH=$PATH\",
  \"XDG_RUNTIME_DIR=$AETHER_HOME/run\", \"WAYLAND_DISPLAY=$AETHER_HOME/run/wayland-aether\""
APPS=""
for R in $RUNS; do
  S=${R%:*}; F=${R#*:}
  APPS="$APPS{\"name\": \"v$S-$F\", \"cwd\": \"$AETHER_HOME/home\", \"argv\": [$ENV, \"$MPV\", \"--no-config\", \"--fs\", \"--no-audio\",
    \"--vo=wlshm\", \"--hwdec=no\", \"--loop-file=inf\", \"--osd-level=0\", \"--no-keepaspect\", \"$CLIPS/clip-$S-$F.avi\"]},"
done
cat > "$AETHER_HOME/config.json" <<JSON
{"stream": {"mode": "$MODE", "quality": "high"}, "apps": [${APPS%,}]}
JSON

"$BIN" daemon > "$AETHER_HOME/daemon.log" 2>&1 & DPID=$!; PIDS+=($DPID)
retry '"$BIN" status' || { echo "daemon did not start"; exit 1; }
"$BIN" compositor > "$AETHER_HOME/comp.log" 2>&1 & CPID=$!; PIDS+=($CPID)
retry '! "$BIN" window list | grep -q "no compositor"' || { echo "compositor did not attach"; exit 1; }
TOKEN=$(cat "$AETHER_HOME/run/token")
mkdir -p "$AETHER_HOME/viewer-xdg"
XDG_RUNTIME_DIR="$AETHER_HOME/viewer-xdg" "$CHROMIUM" --headless=new --no-sandbox \
  --user-data-dir="$AETHER_HOME/chrome" --window-size=1920,1200 --remote-debugging-address=127.0.0.1 \
  --remote-debugging-port=$DEVTOOLS about:blank > "$AETHER_HOME/chrome.log" 2>&1 & HPID=$!; PIDS+=($HPID)
"$CHROMIUM" --version > "$OUT/versions-aether.txt" 2>/dev/null || true
"$MPV" --no-config --version 2>/dev/null | head -1 >> "$OUT/versions-aether.txt" || true
# the login token stays in this URL, which only goes to aether-probe.mjs's argv
URL="http://127.0.0.1:$AETHER_PORT/login?token=$TOKEN&next=%2Fdesktop"

for rep in $REPS; do
  for R in $RUNS; do
    S=${R%:*}; F=${R#*:}; W=${S%x*}; H=${S#*x}
    BEFORE=" $("$BIN" window list | awk '/^wl/{print $1}' | tr '\n' ' ') "
    "$BIN" window launch "v$S-$F" > /dev/null
    w=""
    for _ in $(seq 1 100); do
      w=$("$BIN" window list | awk -v b="$BEFORE" '/^wl/ && index(b, " " $1 " ") == 0 {print $1; exit}')
      [ -n "$w" ] && break; sleep 0.1
    done
    [ -n "$w" ] || { echo "no window for $R"; continue; }
    MPID=$(pgrep -n -f "clip-$S-$F.avi" || true)
    NAME=aether-$MODE-$S-$F-r$rep
    # the desktop page's bar is 36 px high: the tile, so the window, is W x H
    SARGS="[\"$PY\", \"$D/sampler.py\", \"$SPORT\", \"server:=$CPID,$DPID\", \"client=$HPID\", \"player=$MPID\"]"
    node "$D/aether-probe.mjs" $DEVTOOLS "$URL" "$w" "$W" "$H" "$F" "$W" $((H + 36)) "$SECS" "$SARGS" \
      > "$OUT/$NAME.json" || true
    echo "$NAME $(head -c 400 "$OUT/$NAME.json")"
    "$BIN" window close "$w" > /dev/null 2>&1 || true
    retry '! "$BIN" window list | grep -q "^$w "' || true
    sleep 1
  done
done
grep -i "slow\|libvpx\|cannot\|codec" "$AETHER_HOME/comp.log" | head -20 > "$OUT/aether-comp-notes.txt" || true
