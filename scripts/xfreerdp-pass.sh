#!/usr/bin/env bash
# Start xfreerdp with a password without it touching argv, the environment or
# a log: all arguments go through /args-from:stdin (one per line), and the
# password line is read from the (0600) file straight into the pipe.
# Usage: xfreerdp-pass.sh XFREERDP PASSFILE ARG...   (run with DISPLAY set)
X=$1; P=$2; shift 2
{ for a in "$@"; do printf '%s\n' "$a"; done; printf '/p:'; head -n1 "$P"; } | "$X" /args-from:stdin
