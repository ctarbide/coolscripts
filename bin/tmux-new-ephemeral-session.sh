#!/bin/sh
set -eu
thispath=`perl -MCwd=realpath -le'print(realpath(\$ARGV[0]))' -- "${0}"`
thisdir=${thispath%/*}

stamp=`date +%Y-%m-%d_%Hh%Mm%S`
session_id=${stamp}-`"${thisdir}/u0Aa.sh" | head -n 10 | perl -pe chomp`
socket_path=${TMUX_TMPDIR:-/tmp}/tmux-`id -u`/${session_id}

trap '
    tmux -L "${session_id}" kill-server >/dev/null 2>&1 || true
    rm -f "${socket_path}"
    echo "session ${session_id} ended"
' 0

trap 'exit 1' 1 2 3 15

set -- -L "${session_id}"
set -- "$@" -f /dev/null
set -- "$@" start-server
set -- "$@" ';' set-environment -g SESSION_ID "${session_id}"
set -- "$@" ';' set-option -g default-shell /bin/dash
set -- "$@" ';' set-option -g mouse off
set -- "$@" ';' new-session -d -s main /bin/dash
tmux "$@"
tmux -L "${session_id}" -C attach
