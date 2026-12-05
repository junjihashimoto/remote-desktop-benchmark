#!/usr/bin/env bash
# VNC: TigerVNC Xvnc (display :121, RFB on 127.0.0.1:20501, no auth) at the
# size, mpv full-screen on it (software, XShm). Clients, one after the other
# against the same server while the clip loops:
#   rfb-raw / rfb-zrle  rfbprobe.mjs (in-protocol: frames decoded from the
#                       framebuffer it keeps)
#   vncviewer           TigerVNC's viewer, defaults (AutoSelect: Tight/JPEG),
#                       full-screen in its own Xvfb (:131), measured from that
#                       screen with capfps.py
# Tools from PATH: Xvnc, vncviewer, Xvfb, mpv, node, python3, ss.
# Usage: run-vnc.sh OUTDIR "640x480:30 ..." REPS ["rfb-raw rfb-zrle vncviewer"] [SECS] [WARM]
#   REPS: rep numbers, e.g. "1 2 3" or "2"
set -uo pipefail
D=$(cd "$(dirname "$0")" && pwd)
. "$D/common.sh"
OUT=$1; RUNS=$2; REPS=${3:-1}; CLIENTS=${4:-rfb-raw rfb-zrle vncviewer}
SECS=${5:-20}; WARM=${6:-5}
PORT=20501; SD=:121; CD=:131
H0=$WORK/vnc
mkdir -p "$OUT" "$H0"
export HOME=$H0
PIDS=()
cleanup() { for p in "${PIDS[@]}"; do kill "$p" 2>/dev/null || true; done; sleep 0.5; }
trap cleanup EXIT
Xvnc -version > "$OUT/versions-vnc.txt" 2>&1 || true
for rep in $REPS; do
  for R in $RUNS; do
    S=${R%:*}; F=${R#*:}; W=${S%x*}; H=${S#*x}
    Xvnc $SD -geometry "$S" -depth 24 -rfbport $PORT -localhost -interface 127.0.0.1 \
      -SecurityTypes None -AlwaysShared -nolisten tcp -desktop bench > "$H0/xvnc.log" 2>&1 & XP=$!
    sleep 2
    DISPLAY=$SD mpv --no-config --fs --no-audio --vo=x11 --hwdec=no --loop-file=inf \
      --osd-level=0 --no-keepaspect --geometry="$S+0+0" --no-border "$CLIPS/clip-$S-$F.avi" > "$H0/mpv.log" 2>&1 & MP=$!
    sleep 3
    for C in $CLIENTS; do
      NAME=vnc-$C-$S-$F-r$rep
      case $C in
        rfb-raw|rfb-zrle)
          node "$D/rfbprobe.mjs" 127.0.0.1 $PORT "${C#rfb-}" "$F" "$WARM" "$SECS" > "$OUT/$NAME.probe.json" & NP=$!
          python3 "$D/sampler.py" "$WARM" "$SECS" $PORT "server:=$XP" "client=$NP" "player=$MP" > "$OUT/$NAME.sampler.json" & SP=$!
          wait $NP; wait $SP
          ;;
        vncviewer)
          Xvfb $CD -screen 0 "${S}x24" -nolisten tcp > "$H0/cxvfb.log" 2>&1 & CX=$!
          sleep 1
          DISPLAY=$CD vncviewer -FullScreen -geometry "$S+0+0" -SecurityTypes None \
            -Log '*:stderr:30' 127.0.0.1::$PORT > "$OUT/$NAME.viewer.log" 2>&1 & VP=$!
          sleep 2
          python3 "$D/capfps.py" "$LIBX11" $CD "$W" "$H" "$F" "$WARM" "$SECS" > "$OUT/$NAME.probe.json" & NP=$!
          python3 "$D/sampler.py" "$WARM" "$SECS" $PORT "server:=$XP" "client:=$VP" "clientx:=$CX" "player=$MP" > "$OUT/$NAME.sampler.json" & SP=$!
          wait $NP; wait $SP
          kill $VP $CX 2>/dev/null; wait $VP $CX 2>/dev/null
          ;;
      esac
      echo "$NAME $(cat "$OUT/$NAME.probe.json") $(cat "$OUT/$NAME.sampler.json" 2>/dev/null)"
    done
    kill $MP $XP 2>/dev/null; wait $MP $XP 2>/dev/null; sleep 1
  done
done
