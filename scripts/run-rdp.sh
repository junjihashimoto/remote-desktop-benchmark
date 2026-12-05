#!/usr/bin/env bash
# RDP without root. Servers (SERVER):
#   shadow  freerdp-shadow-cli sharing an Xvfb (:122) at the size, mpv on it
#           (X11, software); 127.0.0.1:20502, TLS, no authentication (-auth)
#   weston  weston --backend=rdp (desktop shell, pixman; kiosk-shell gave mpv
#           a 0x0 configure), mpv --fs on it (Wayland, wlshm);
#           127.0.0.1:20503, TLS with a throwaway self-signed cert made here
# Client: xfreerdp full-screen in its own Xvfb (:132), measured from that
# screen with capfps.py. Client variants (VARIANTS):
#   gfx-avc420  /gfx:AVC420     (H.264 in the graphics pipeline)
#   gfx-rfx     /gfx:RFX        (RemoteFX in the graphics pipeline)
#   rfx         -gfx /rfx       (no graphics pipeline, RemoteFX surface bits)
#   legacy      -gfx            (no graphics pipeline: whatever bitmap codec the server picks)
# (weston's RDP backend has no graphics pipeline: a /gfx client gets surface bits)
# Neither server authenticates here, so the client's /u:bench /p:bench are dummies.
# Tools from PATH: Xvfb, freerdp-shadow-cli, weston, xfreerdp, mpv, openssl, python3, ss.
# Usage: run-rdp.sh OUTDIR "640x480:30 ..." REPS SERVER ["gfx-avc420 gfx-rfx legacy"] [SECS] [WARM]
#   REPS: rep numbers, e.g. "1 2 3" or "2"
set -uo pipefail
D=$(cd "$(dirname "$0")" && pwd)
. "$D/common.sh"
OUT=$1; RUNS=$2; REPS=${3:-1}; SERVER=${4:-shadow}; VARIANTS=${5:-gfx-avc420 gfx-rfx legacy}
SECS=${6:-20}; WARM=${7:-5}
SD=:122; CD=:132
H0=$WORK/rdp
mkdir -p "$OUT" "$H0/xdg"; chmod 700 "$H0" "$H0/xdg"
export HOME=$H0
PIDS=()
cleanup() { for p in "${PIDS[@]}"; do kill "$p" 2>/dev/null || true; done; sleep 0.5; }
trap cleanup EXIT
if [ "$SERVER" = weston ]; then
  PORT=20503
  [ -f "$H0/tls.key" ] || openssl req -x509 -newkey rsa:2048 -nodes -days 30 \
    -subj /CN=localhost -keyout "$H0/tls.key" -out "$H0/tls.crt" 2>/dev/null
  weston --version > "$OUT/versions-weston.txt" 2>&1 || true
else
  PORT=20502
fi
xfreerdp /version > "$OUT/versions-freerdp.txt" 2>&1 || true
for rep in $REPS; do
  for R in $RUNS; do
    S=${R%:*}; F=${R#*:}; W=${S%x*}; H=${S#*x}
    if [ "$SERVER" = weston ]; then
      XDG_RUNTIME_DIR=$H0/xdg weston --backend=rdp --shell=desktop --renderer=pixman \
        --width="$W" --height="$H" --address=127.0.0.1 --port=$PORT --socket=wl-brd --no-resizeable \
        --rdp-tls-cert="$H0/tls.crt" --rdp-tls-key="$H0/tls.key" --no-config > "$H0/weston.log" 2>&1 & XP=$!; SRV="server:=$XP"
      # (mpv starts once a peer is connected: before that the output has no size)
      MP=""
    else
      Xvfb $SD -screen 0 "${S}x24" -nolisten tcp > "$H0/sxvfb.log" 2>&1 & XP=$!
      sleep 1
      DISPLAY=$SD freerdp-shadow-cli /bind-address:127.0.0.1 /port:$PORT -auth /sec:tls \
        > "$H0/shadow.log" 2>&1 & SH=$!; SRV="server:=$XP,$SH"
      DISPLAY=$SD mpv --no-config --fs --no-audio --vo=x11 --hwdec=no --loop-file=inf \
        --osd-level=0 --no-keepaspect --geometry="$S+0+0" --no-border "$CLIPS/clip-$S-$F.avi" > "$H0/mpv.log" 2>&1 & MP=$!
    fi
    sleep 3
    for V in $VARIANTS; do
      NAME=rdp-$SERVER-$V-$S-$F-r$rep
      case $V in gfx-avc420) G=/gfx:AVC420 ;; gfx-rfx) G=/gfx:RFX ;; rfx) G="-gfx /rfx" ;; legacy) G=-gfx ;; esac
      Xvfb $CD -screen 0 "${S}x24" -nolisten tcp > "$H0/cxvfb.log" 2>&1 & CX=$!
      sleep 1
      DISPLAY=$CD xfreerdp /v:127.0.0.1:$PORT /u:bench /p:bench /cert:ignore /sec:tls \
        /f /size:"$S" /bpp:32 $G /audio-mode:2 /network:lan /log-level:INFO > "$OUT/$NAME.client.log" 2>&1 & VP=$!
      sleep 3
      if [ "$SERVER" = weston ]; then
        XDG_RUNTIME_DIR=$H0/xdg WAYLAND_DISPLAY=wl-brd mpv --no-config --fs --no-audio --vo=wlshm \
          --hwdec=no --loop-file=inf --osd-level=0 --no-keepaspect "$CLIPS/clip-$S-$F.avi" > "$H0/mpv.log" 2>&1 & MP=$!
        sleep 2
      fi
      python3 "$D/capfps.py" "$LIBX11" $CD "$W" "$H" "$F" "$WARM" "$SECS" > "$OUT/$NAME.probe.json" & NP=$!
      python3 "$D/sampler.py" "$WARM" "$SECS" $PORT "$SRV" "client:=$VP" "clientx:=$CX" "player=$MP" > "$OUT/$NAME.sampler.json" & SP=$!
      wait $NP; wait $SP
      [ "$SERVER" = weston ] && { kill $MP 2>/dev/null; wait $MP 2>/dev/null; }
      kill $VP 2>/dev/null; wait $VP 2>/dev/null; kill $CX 2>/dev/null; wait $CX 2>/dev/null
      echo "$NAME $(cat "$OUT/$NAME.probe.json") $(cat "$OUT/$NAME.sampler.json" 2>/dev/null)"
      sleep 1
    done
    kill $MP 2>/dev/null; wait $MP 2>/dev/null
    [ -n "${SH:-}" ] && { kill $SH 2>/dev/null; wait $SH 2>/dev/null; }
    kill $XP 2>/dev/null; wait $XP 2>/dev/null; sleep 1
  done
done
