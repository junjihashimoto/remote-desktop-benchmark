#!/usr/bin/env bash
# xrdp (xorgxrdp): NOT measured (login could not be set up in the test
# environment). Kept for a new attempt.
# A system xrdp + sesman on 127.0.0.1:3389, Xorg with xorgxrdp, session = an
# xterm, as a dedicated local test user (RDP_USER, not us).
# The password is read from RDP_PASSWORD_FILE (0600) by xfreerdp on stdin
# (/from-stdin); it never appears in argv, the environment or a log.
# Per run: xfreerdp full-screen at WxH in its own Xvfb (:135); xdotool types
# the mpv command into the remote xterm (REMOTE_MPV, and a world-readable copy
# of the clips in PUBLIC_CLIPS, see clips-public.sh), measure with capfps.py,
# then 'q' quits mpv and the client disconnects (the session stays and is
# reused, resized to the next client size). LOGOUT=1 at the end types `exit`
# into the xterm, which ends the session.
# Bandwidth is measured on the client's side (the server's sockets belong to
# another user): bytes received on connections to port 3389.
# Environment:
#   RDP_PASSWORD_FILE  required: file with the test user's password
#   RDP_USER           default rdpbench
#   REMOTE_MPV         mpv command as seen by the remote session (default mpv)
#   PUBLIC_CLIPS       default /tmp/rdbench-clips
# Tools from PATH: Xvfb, xfreerdp, xdotool, pgrep, python3, ss.
# Usage: run-xorgxrdp.sh OUTDIR "640x480:30 ..." REPS ["default gfx-avc420 legacy"] [SECS] [WARM] [LOGOUT=0|1]
set -uo pipefail
D=$(cd "$(dirname "$0")" && pwd)
. "$D/common.sh"
OUT=$1; RUNS=$2; REPS=${3:-1}; VARIANTS=${4:-default gfx-avc420 legacy}
SECS=${5:-20}; WARM=${6:-5}; LOGOUT=${7:-0}
PASSFILE=${RDP_PASSWORD_FILE:?set RDP_PASSWORD_FILE to a 0600 file with the password}
RUSER=${RDP_USER:-rdpbench}
RMPV=${REMOTE_MPV:-mpv}
PCLIPS=${PUBLIC_CLIPS:-/tmp/rdbench-clips}
CD=:135
H0=$WORK/xorgxrdp
mkdir -p "$OUT" "$H0"
export HOME=$H0
[ -r "$PASSFILE" ] || { echo "cannot read RDP_PASSWORD_FILE"; exit 1; }
connect() {   # S G LOG
  Xvfb $CD -screen 0 "${1}x24" -nolisten tcp > "$H0/cxvfb.log" 2>&1 & CX=$!
  sleep 1
  DISPLAY=$CD xfreerdp /v:127.0.0.1:3389 /u:"$RUSER" /d:WORKGROUP /from-stdin:force /sec:tls /cert:ignore \
    /f /size:"$1" /bpp:32 $2 /audio-mode:2 -clipboard /network:lan /log-level:INFO > "$3" 2>&1 < "$PASSFILE" & VP=$!
  sleep 8
}
disconnect() { kill $VP 2>/dev/null; wait $VP 2>/dev/null; kill $CX 2>/dev/null; wait $CX 2>/dev/null; sleep 1; }
xdo() { DISPLAY=$CD xdotool "$@"; }
for rep in $REPS; do
  for R in $RUNS; do
    S=${R%:*}; F=${R#*:}; W=${S%x*}; H=${S#*x}
    for V in $VARIANTS; do
      NAME=xorgxrdp-$V-$S-$F-r$rep
      case $V in default) G="" ;; gfx) G=/gfx ;; gfx-avc420) G=/gfx:AVC420 ;; gfx-rfx) G=/gfx:RFX ;; legacy) G=-gfx ;; esac
      connect "$S" "$G" "$OUT/$NAME.client.log"
      # the pointer over the xterm (top left), then the command
      xdo mousemove 30 30
      sleep 0.5
      xdo type --delay 3 "$RMPV --no-config --fs --no-audio --vo=x11 --hwdec=no --loop-file=inf --osd-level=0 --no-keepaspect --geometry=$S+0+0 --no-border $PCLIPS/clip-$S-$F.avi >/dev/null 2>&1 &"
      xdo key Return
      sleep 4
      SRV=$(pgrep -d, -x xrdp); XO=$(pgrep -d, -u "$RUSER" Xorg); MP=$(pgrep -n -u "$RUSER" -f "clip-$S-$F.avi")
      python3 "$D/capfps.py" "$LIBX11" $CD "$W" "$H" "$F" "$WARM" "$SECS" > "$OUT/$NAME.probe.json" & NP=$!
      python3 "$D/sampler.py" "$WARM" "$SECS" d3389 "server:=$SRV,$XO" "client:=$VP" "clientx:=$CX" "player:=$MP" > "$OUT/$NAME.sampler.json" & SP=$!
      wait $NP; wait $SP
      echo "$NAME $(cat "$OUT/$NAME.probe.json") $(cat "$OUT/$NAME.sampler.json" 2>/dev/null)"
      # quit mpv (the pointer is over its window)
      xdo key q
      sleep 1
      pgrep -u "$RUSER" -f "clip-$S-$F.avi" > /dev/null && echo "  (mpv still running in the session)"
      disconnect
    done
  done
done
if [ "$LOGOUT" = 1 ]; then
  connect 640x480 "" "$H0/logout.client.log"
  xdo mousemove 30 30; sleep 0.5
  xdo type --delay 3 "exit"; xdo key Return
  sleep 3
  disconnect
  echo "processes left as $RUSER: $(pgrep -c -u "$RUSER")"
fi
