#!/bin/sh

set -eu

thispath=`perl -MCwd=realpath -le'print(realpath(\$ARGV[0]))' -- "${0}"`
thisdir=${thispath%/*}
binpath=${thisdir}/../bin

cd "${thisdir}"

normalize_args_sh=${NORMALIZE_ARGS_SH:-${binpath}/normalize-args.sh}
normalize_args_pl=${NORMALIZE_ARGS_PL:-${binpath}/normalize-args.pl}

run_test_sh(){
    prefix=$1; shift
    echo "**** testing \"${prefix}\" (sh + perl `perl -V:version`)"
    cat "${prefix}.input" | "${normalize_args_sh}" - >"${prefix}.got"
    if ! cmp "${prefix}.expected" "${prefix}.got"; then
        colordiff -u "${prefix}.expected" "${prefix}.got"
    fi
}

run_test_sh__pristine_environment(){
    prefix=$1; shift
    echo "**** testing \"${prefix}\" (sh + perl `run-pristine-environment.sh perl -V:version`)"
    cat "${prefix}.input" | run-pristine-environment.sh "${normalize_args_sh}" - >"${prefix}.got"
    if ! cmp "${prefix}.expected" "${prefix}.got"; then
        colordiff -u "${prefix}.expected" "${prefix}.got"
    fi
}

run_test_pl(){
    prefix=$1; shift
    echo "**** testing \"${prefix}\" (perl `perl -V:version`)"
    cat "${prefix}.input" | "${normalize_args_pl}" - >"${prefix}.got"
    if ! cmp "${prefix}.expected" "${prefix}.got"; then
        colordiff -u "${prefix}.expected" "${prefix}.got"
    fi
}

run_test_pl__pristine_environment(){
    prefix=$1; shift
    echo "**** testing \"${prefix}\" (perl `run-pristine-environment.sh perl -V:version`)"
    cat "${prefix}.input" | run-pristine-environment.sh "${normalize_args_pl}" - >"${prefix}.got"
    if ! cmp "${prefix}.expected" "${prefix}.got"; then
        colordiff -u "${prefix}.expected" "${prefix}.got"
    fi
}

run_test(){
    run_test_sh "$@"
    run_test_sh__pristine_environment "$@"

    run_test_pl "$@"
    run_test_pl__pristine_environment "$@"
}

run_test ./normalize-args_test1
run_test ./normalize-args_test2

# perl -lpe'$_ = qq{ ${_} }' <normalize-args_test1.input >normalize-args_test3.input
run_test ./normalize-args_test3

echo all pass
