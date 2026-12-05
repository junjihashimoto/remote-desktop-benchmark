#!/usr/bin/env bash
# For run-xorgxrdp.sh: the remote session runs as another local user, which
# cannot read our clips.
#   make    a world-readable copy of the clips in PUBLIC_CLIPS
#   remove  delete it again
# PUBLIC_CLIPS defaults to /tmp/rdbench-clips (the same default as run-xorgxrdp.sh).
set -euo pipefail
D=$(cd "$(dirname "$0")" && pwd)
. "$D/common.sh"
P=${PUBLIC_CLIPS:-/tmp/rdbench-clips}
case ${1:-} in
  make) mkdir -p "$P"; chmod 0755 "$P"; cp "$CLIPS"/clip-*.avi "$P/"; chmod 0644 "$P"/*.avi; ls -la "$P" ;;
  remove) rm -rf "$P"; echo "removed $P" ;;
  *) echo "usage: clips-public.sh make|remove" >&2; exit 2 ;;
esac
