#!/usr/bin/env bash
# xrdp -> Xvnc proxy (not xorgxrdp), no root and no sesman:
#   Xvnc :123 at the size (VncAuth, RFB on 127.0.0.1:20505), mpv full-screen
#   on it (X11, software);
#   xrdp 0.10 in the foreground (-n) with its own xrdp.ini: listens on
#   127.0.0.1:20504, TLS with a throwaway self-signed cert, autorun straight
#   into a libvnc.so session that connects to the Xvnc (no login screen).
# The VNC password between xrdp and Xvnc is a random throwaway made at start,
# kept only in 0600 files under $WORK/xrdp (xrdp.ini needs it in clear) and
# never printed. The RDP client's /u:na /p:na are dummies (autorun, no login).
# Client: xfreerdp full-screen in its own Xvfb (:133), measured with capfps.py.
# Tools from PATH: Xvnc, vncpasswd, xrdp, Xvfb, xfreerdp, mpv, openssl, python3, ss.
# Usage: run-xrdp.sh OUTDIR "640x480:30 ..." REPS ["gfx-rfx legacy"] [SECS] [WARM]
set -uo pipefail
D=$(cd "$(dirname "$0")" && pwd)
. "$D/common.sh"
OUT=$1; RUNS=$2; REPS=${3:-1}; VARIANTS=${4:-gfx-rfx legacy}
SECS=${5:-20}; WARM=${6:-5}
PORT=20504; VPORT=20505; SD=:123; CD=:133
H0=$WORK/xrdp
mkdir -p "$OUT" "$H0"; chmod 700 "$H0"
export HOME=$H0
PIDS=()
cleanup() { for p in "${PIDS[@]}"; do kill "$p" 2>/dev/null || true; done; sleep 0.5; }
trap cleanup EXIT
# throwaway VNC password and TLS cert (files 0600)
umask 077
PW=$(head -c 12 /dev/urandom | od -An -tx1 | tr -d ' \n' | head -c 8)
printf '%s\n' "$PW" | vncpasswd -f > "$H0/vncpasswd"
[ -f "$H0/tls.key" ] || openssl req -x509 -newkey rsa:2048 -nodes -days 30 \
  -subj /CN=localhost -keyout "$H0/tls.key" -out "$H0/tls.crt" 2>/dev/null
cat > "$H0/xrdp.ini" <<INI
[Globals]
ini_version=1
fork=false
port=tcp://127.0.0.1:$PORT
tcp_nodelay=true
security_layer=tls
crypt_level=none
certificate=$H0/tls.crt
key_file=$H0/tls.key
ssl_protocols=TLSv1.2, TLSv1.3
autorun=xvnc
allow_channels=true
bitmap_cache=true
bitmap_compression=true
bulk_compression=true
max_bpp=32
use_fastpath=both

[Logging]
LogFile=$H0/xrdp.log
LogLevel=INFO
EnableSyslog=false
EnableConsole=true
ConsoleLevel=INFO

[Channels]
rdpdr=false
rdpsnd=false
drdynvc=true
cliprdr=false
rail=false
xrdpvr=false

[xvnc]
name=xvnc
lib=libvnc.so
username=na
password=$PW
ip=127.0.0.1
port=$VPORT
INI
unset PW
umask 022
xrdp --version > "$OUT/versions-xrdp.txt" 2>&1 || true
for rep in $REPS; do
  for R in $RUNS; do
    S=${R%:*}; F=${R#*:}; W=${S%x*}; H=${S#*x}
    Xvnc $SD -geometry "$S" -depth 24 -rfbport $VPORT -localhost -interface 127.0.0.1 \
      -SecurityTypes VncAuth -PasswordFile "$H0/vncpasswd" -AlwaysShared -nolisten tcp -desktop bench > "$H0/xvnc.log" 2>&1 & XP=$!
    sleep 2
    DISPLAY=$SD mpv --no-config --fs --no-audio --vo=x11 --hwdec=no --loop-file=inf \
      --osd-level=0 --no-keepaspect --geometry="$S+0+0" --no-border "$CLIPS/clip-$S-$F.avi" > "$H0/mpv.log" 2>&1 & MP=$!
    xrdp -n -c "$H0/xrdp.ini" > "$H0/xrdp-console.log" 2>&1 & RP=$!
    sleep 3
    for V in $VARIANTS; do
      NAME=xrdp-vncproxy-$V-$S-$F-r$rep
      case $V in gfx-avc420) G=/gfx:AVC420 ;; gfx-rfx) G=/gfx:RFX ;; rfx) G="-gfx /rfx" ;; legacy) G=-gfx ;; esac
      Xvfb $CD -screen 0 "${S}x24" -nolisten tcp > "$H0/cxvfb.log" 2>&1 & CX=$!
      sleep 1
      DISPLAY=$CD xfreerdp /v:127.0.0.1:$PORT /u:na /p:na /cert:ignore /sec:tls \
        /f /size:"$S" /bpp:32 $G /audio-mode:2 /network:lan /log-level:INFO > "$OUT/$NAME.client.log" 2>&1 & VP=$!
      sleep 4
      python3 "$D/capfps.py" "$LIBX11" $CD "$W" "$H" "$F" "$WARM" "$SECS" > "$OUT/$NAME.probe.json" & NP=$!
      python3 "$D/sampler.py" "$WARM" "$SECS" $PORT "server=$XP,$RP" "client:=$VP" "clientx:=$CX" "player=$MP" > "$OUT/$NAME.sampler.json" & SP=$!
      wait $NP; wait $SP
      kill $VP 2>/dev/null; wait $VP 2>/dev/null; kill $CX 2>/dev/null; wait $CX 2>/dev/null
      echo "$NAME $(cat "$OUT/$NAME.probe.json") $(cat "$OUT/$NAME.sampler.json" 2>/dev/null)"
      sleep 1
    done
    kill $RP $MP 2>/dev/null; wait $RP $MP 2>/dev/null
    kill $XP 2>/dev/null; wait $XP 2>/dev/null; sleep 1
  done
done
