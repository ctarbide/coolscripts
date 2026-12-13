#!/bin/sh

set -eu

die(){ ev=$1; shift; for msg in "$@"; do echo "${msg}"; done; exit "${ev}"; }

opts= args= argsonly=
collect_for= collect=
has_option_l=

for arg do
    if [ x"${collect}" = xtrue ]; then
        opts="${opts:+${opts} }'${arg}'"
        collect_for= collect=
        continue
    fi
    if [ x"${argsonly}" = x ]; then
        case "${arg}" in
            -l) opts="${opts:+${opts} }'${arg}'"
                collect_for=${arg} collect=true
                has_option_l=true
                ;;
            -t) opts="${opts:+${opts} }'${arg}'"
                collect_for=${arg} collect=true
                ;;
            --) argsonly=true ;;
            -*) opts="${opts:+${opts} }'${arg}'"
                ;;
            *) args="${args:+${args} }'${arg}'"	;;
        esac
    else
        args="${args:+${args} }'${arg}'"
    fi
done

if [ x"${collect}" = xtrue ]; then
    die 1 "error: argument value is missing for \"${collect_for}\" option"
fi

eval "set -- ${args}"

dir=${1:-.}
argv=

if [ $# -gt 0 ]; then
    shift
    for arg do
        argv="${argv:+${argv} }'${arg}'"
    done
fi

test x"${dir}" = x. -o -d "${dir}" || die 1 "error: \"${dir}\" is not a directory"

realdir=`perl -MCwd=realpath -le'print(realpath(\$ARGV[0]))' -- "${dir}"`

if [ x"${has_option_l}" = x ]; then
    opts="${opts:+${opts} }'-l' '25%'"
fi

eval "set -- -c '${realdir}' ${opts} -- ${argv}"
exec tmux split-window "$@"
