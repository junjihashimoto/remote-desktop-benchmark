# Shared settings, sourced by the run-*.sh scripts (D = the scripts directory).
# Every tool is taken from PATH. Override any of these from the environment.
#   CLIPS   the test clips (make-clips.sh), default ../clips
#   WORK    scratch directory for logs, X/Wayland sockets, TLS material
#   LIBX11  libX11 shared object for capfps.py / xshot.py (ctypes); a soname
#           is enough when the loader finds it, otherwise give a full path
ROOT=$(cd "$D/.." && pwd)
CLIPS=${CLIPS:-$ROOT/clips}
WORK=${WORK:-${TMPDIR:-/tmp}/rdbench}
LIBX11=${LIBX11:-libX11.so.6}
mkdir -p "$WORK"
chmod 700 "$WORK"
