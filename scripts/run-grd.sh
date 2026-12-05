#!/usr/bin/env bash
# GNOME Remote Desktop, headless, as a normal user: a private network
# namespace (unprivileged user namespace; only its own loopback, because
# gnome-remote-desktop has no bind-address setting and listens on all
# addresses), a mount namespace that hides /dev/dri (so mutter composes in
# software, llvmpipe, like every other method here), and a private D-Bus
# session bus, then grd-session.sh.
# Builds grduser.so (see grduser.c) into $WORK/grd first, with cc from PATH.
# Tools from PATH: unshare, ip, mount, dbus-run-session, cc, and what
# grd-session.sh needs.
# Usage: run-grd.sh OUTDIR COMPOSITOR "640x480:30 ..." REPS MODE [SECS] [WARM]
#   COMPOSITOR: mutter | shell    MODE: measure | check
set -euo pipefail
D=$(cd "$(dirname "$0")" && pwd)
. "$D/common.sh"
mkdir -p "$WORK/grd"
export GRDPRE=$WORK/grd/grduser.so
[ -f "$GRDPRE" ] || cc -shared -fPIC -O2 -o "$GRDPRE" "$D/grduser.c" -ldl
# our own uid/gid, for the nested user namespace in netns.sh
export BRD_UID=$(id -u) BRD_GID=$(id -g)
export WORK
exec env NO_GPU=1 unshare -r -n -m bash "$D/netns.sh" \
  dbus-run-session -- bash "$D/grd-session.sh" "$@"
