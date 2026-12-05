#!/usr/bin/env bash
# Inside a private network namespace and a private D-Bus session bus
# (dbus-run-session, see run-grd.sh): PipeWire + WirePlumber, a headless
# compositor with no monitor of its own (mutter or gnome-shell),
# gnome-remote-desktop-daemon --headless configured with grdctl. Then either a
# quick check (MODE=check) or the measurement (MODE=measure) with xfreerdp in
# an Xvfb + capfps.py.
#
# Environment:
#   GRDPRE             grduser.so (built by run-grd.sh)
#   GRD_DAEMON         gnome-remote-desktop-daemon (default: ../libexec next to
#                      grdctl from PATH)
#   GRD_PASSWORD_FILE  file holding the RDP password to configure (optional;
#                      default: a random throwaway written to a 0600 file in
#                      $WORK/grd). It is never printed; the client gets it on
#                      stdin through xfreerdp-pass.sh. grdctl takes it as an
#                      argument, inside the private namespaces.
#   MESA               a Mesa install to use for software GL (optional), for
#                      hosts without a system GL driver path, e.g. on NixOS:
#                      MESA=$(nix build --no-link --print-out-paths nixpkgs#mesa)
#   VARIANTS           client variants, default "gfx gfx-avc420"
# Tools from PATH: grdctl, mutter or gnome-shell, pipewire, wireplumber,
# Xvfb, xfreerdp, mpv, openssl, python3, ss.
# Usage: grd-session.sh OUTDIR COMPOSITOR "640x480:30 ..." REPS MODE [SECS] [WARM]
set -uo pipefail
D=$(cd "$(dirname "$0")" && pwd)
. "$D/common.sh"
OUT=$1; COMP=$2; RUNS=$3; REPS=$4; MODE=$5; SECS=${6:-20}; WARM=${7:-5}
H0=$WORK/grd
PORT=20506; CD=:134
GRDPRE=${GRDPRE:-$H0/grduser.so}
GRD_DAEMON=${GRD_DAEMON:-$(dirname "$(dirname "$(readlink -f "$(command -v grdctl)")")")/libexec/gnome-remote-desktop-daemon}
GRD_USER=bench
export HOME=$H0/userhome XDG_RUNTIME_DIR=$H0/run
export XDG_CONFIG_HOME=$HOME/.config XDG_DATA_HOME=$HOME/.local/share
# settings in a keyfile (no dconf service on this private bus)
export GSETTINGS_BACKEND=keyfile
# software GL for mutter from a given Mesa (llvmpipe)
if [ -n "${MESA:-}" ]; then
  export __EGL_VENDOR_LIBRARY_FILENAMES=$MESA/share/glvnd/egl_vendor.d/50_mesa.json
  export LIBGL_DRIVERS_PATH=$MESA/lib/dri GBM_BACKENDS_PATH=$MESA/lib/gbm
fi
export LIBGL_ALWAYS_SOFTWARE=1
mkdir -p "$HOME" "$XDG_RUNTIME_DIR" "$OUT"; chmod 700 "$H0" "$XDG_RUNTIME_DIR"
PIDS=()
cleanup() { for p in "${PIDS[@]}"; do kill "$p" 2>/dev/null || true; done; sleep 0.5; }
trap cleanup EXIT
# throwaway TLS cert and (unless given) password, files 0600
umask 077
[ -f "$H0/tls.key" ] || openssl req -x509 -newkey rsa:2048 -nodes -days 30 \
  -subj /CN=localhost -keyout "$H0/tls.key" -out "$H0/tls.crt" 2>/dev/null
PASSFILE=${GRD_PASSWORD_FILE:-$H0/grd.pass}
[ -f "$PASSFILE" ] || head -c 12 /dev/urandom | od -An -tx1 | tr -d ' \n' > "$PASSFILE"
umask 022
# no system user "gnome-remote-desktop" exists: grdctl and the daemon crash on
# getpwnam() returning NULL; grduser.so answers that one lookup (see grduser.c)
GRDCTL="env LD_PRELOAD=$GRDPRE grdctl --headless"
$GRDCTL rdp set-tls-cert "$H0/tls.crt"
$GRDCTL rdp set-tls-key "$H0/tls.key"
$GRDCTL rdp set-credentials "$GRD_USER" "$(head -n1 "$PASSFILE")"
$GRDCTL rdp set-port $PORT
$GRDCTL rdp disable-port-negotiation
$GRDCTL rdp disable-view-only
$GRDCTL rdp enable
# `grdctl rdp enable` also tries to enable a systemd user unit, which does not
# exist here, and then leaves the setting off: set it in the keyfile directly
python3 - "$XDG_CONFIG_HOME/glib-2.0/settings/keyfile" <<'PY'
import configparser, sys
c = configparser.ConfigParser(interpolation=None); c.optionxform = str
c.read(sys.argv[1])
g = 'org/gnome/desktop/remote-desktop/rdp'
if g not in c: c[g] = {}
c[g]['view-only'] = 'false'
h = g + '/headless'          # the headless daemon has its own enable key
if h not in c: c[h] = {}
c[h]['enable'] = 'true'
with open(sys.argv[1], 'w') as f: c.write(f, space_around_delimiters=False)
PY
$GRDCTL status > "$H0/grdctl-status.txt" 2>&1
pipewire > "$H0/pipewire.log" 2>&1 & PIDS+=($!)
sleep 1
wireplumber > "$H0/wireplumber.log" 2>&1 & PIDS+=($!)
sleep 1
for rep in $REPS; do
  for R in $RUNS; do
    S=${R%:*}; F=${R#*:}; W=${S%x*}; H=${S#*x}
    case $COMP in
      # no --virtual-monitor: the RDP client's own virtual monitor is then the only one
      mutter) mutter --wayland --no-x11 --headless --wayland-display=wl-grd > "$H0/comp.log" 2>&1 & CP=$! ;;
      shell) gnome-shell --wayland --no-x11 --headless --wayland-display=wl-grd > "$H0/comp.log" 2>&1 & CP=$! ;;
    esac
    PIDS+=($CP)
    sleep 4
    DBG=""; [ "$MODE" = check ] && DBG="G_MESSAGES_DEBUG=all"
    env $DBG LD_PRELOAD="$GRDPRE" "$GRD_DAEMON" --headless > "$H0/grd.log" 2>&1 & GP=$!; PIDS+=($GP)
    sleep 3
    if [ "$MODE" = check ]; then
      echo "--- listening"; ss -ltnp
      echo "--- grdctl status"; cat "$H0/grdctl-status.txt"
      echo "--- keyfile"; cat "$XDG_CONFIG_HOME/glib-2.0/settings/keyfile"
      echo "--- comp.log"; tail -15 "$H0/comp.log"
      echo "--- grd.log"; tail -25 "$H0/grd.log"
    fi
    # (gnome-remote-desktop requires the graphics pipeline: a client without /gfx is refused.
    # A headless session gives each RDP client its own new virtual monitor of the
    # client's size, so mpv starts after the client is connected, then goes full-screen there.
    # The FUSE clipboard cannot work in a user namespace and aborts the daemon: -clipboard.)
    for V in ${VARIANTS:-gfx gfx-avc420}; do
      NAME=grd-headless-$V-$S-$F-r$rep
      case $V in gfx) GF=/gfx ;; gfx-avc420) GF=/gfx:AVC420 ;; gfx-rfx) GF=/gfx:RFX ;; esac
      Xvfb $CD -screen 0 "${S}x24" -nolisten tcp > "$H0/cxvfb.log" 2>&1 & CX=$!
      sleep 1
      DISPLAY=$CD bash "$D/xfreerdp-pass.sh" xfreerdp "$PASSFILE" /v:127.0.0.1:$PORT /u:$GRD_USER /cert:ignore \
        /f /size:"$S" /bpp:32 $GF /audio-mode:2 -clipboard /network:lan /log-level:INFO > "$OUT/$NAME.client.log" 2>&1 & VP=$!
      sleep 4
      WAYLAND_DISPLAY=wl-grd mpv --no-config --fs --no-audio --vo=wlshm --hwdec=no --loop-file=inf \
        --osd-level=0 --no-keepaspect "$CLIPS/clip-$S-$F.avi" > "$H0/mpv.log" 2>&1 & MP=$!; PIDS+=($MP)
      sleep 3
      python3 "$D/capfps.py" "$LIBX11" $CD "$W" "$H" "$F" "$WARM" "$SECS" > "$OUT/$NAME.probe.json" & NP=$!
      python3 "$D/sampler.py" "$WARM" "$SECS" $PORT "server:=$CP,$GP" "client=$VP" "clientx:=$CX" "player=$MP" > "$OUT/$NAME.sampler.json" & SP=$!
      wait $NP; wait $SP
      kill $MP 2>/dev/null; wait $MP 2>/dev/null
      pkill -P $VP 2>/dev/null; kill $VP 2>/dev/null; wait $VP 2>/dev/null; kill $CX 2>/dev/null; wait $CX 2>/dev/null
      echo "$NAME $(cat "$OUT/$NAME.probe.json") $(cat "$OUT/$NAME.sampler.json" 2>/dev/null)"
      [ "$MODE" = check ] && { echo "--- client log"; grep -i "error\|gfx\|codec\|h264\|avc" "$OUT/$NAME.client.log" | head -15; echo "--- grd.log"; tail -15 "$H0/grd.log"; }
      sleep 1
    done
    kill $GP 2>/dev/null; wait $GP 2>/dev/null
    kill $CP 2>/dev/null; wait $CP 2>/dev/null; sleep 1
  done
done
