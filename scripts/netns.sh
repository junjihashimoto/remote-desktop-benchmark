#!/usr/bin/env bash
# Run a command in a private network namespace (only its own loopback),
# without root: an unprivileged user namespace brings lo up, then a nested
# user namespace maps us back to our own uid/gid (BRD_UID / BRD_GID, set by
# run-grd.sh) so programs see a normal user.
# With NO_GPU=1 (needs a mount namespace too: unshare -r -n -m) an empty tmpfs
# hides /dev/dri, so the compositor renders in software like everything else.
# Usage: unshare -r -n [-m] bash netns.sh COMMAND...
set -e
: "${BRD_UID:?set BRD_UID (run-grd.sh does)}" "${BRD_GID:?set BRD_GID}"
ip link set lo up
if [ "${NO_GPU:-}" = 1 ]; then mount -t tmpfs none /dev/dri; fi
exec unshare -U --map-user="$BRD_UID" --map-group="$BRD_GID" -- "$@"
