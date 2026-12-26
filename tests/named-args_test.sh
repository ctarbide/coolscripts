#!/bin/sh

set -eu

thispath=`perl -MCwd=realpath -le'print(realpath(\$ARGV[0]))' -- "${0}"`
thisdir=${thispath%/*}
binpath=${thisdir}/../bin

cd "${thisdir}"

normalize_args_sets=${NORMALIZE_ARGS_SET:-${binpath}/normalize-args-as-sets.pl}
normalize_args_nw=${NORMALIZE_ARGS_NW:-${binpath}/normalize-args-as-nw.pl}

run_test_sets(){
    prefix=$1; shift
    echo "**** testing \"${prefix}\" (sh + perl `perl -V:version`)"
    cat "${prefix}.input" | "${normalize_args_sets}" - >"${prefix}.got"
    if ! cmp "${prefix}.expected" "${prefix}.got"; then
        colordiff -u "${prefix}.expected" "${prefix}.got"
    fi
}

run_test_sets_pristine_environment(){
    prefix=$1; shift
    echo "**** testing \"${prefix}\" (sh + perl `run-pristine-environment.sh perl -V:version`)"
    cat "${prefix}.input" | run-pristine-environment.sh "${normalize_args_sets}" - >"${prefix}.got"
    if ! cmp "${prefix}.expected" "${prefix}.got"; then
        colordiff -u "${prefix}.expected" "${prefix}.got"
    fi
}

run_test_nw(){
    prefix=$1; shift
    echo "**** testing \"${prefix}\" (sh + perl `perl -V:version`)"
    cat "${prefix}.input" | "${normalize_args_nw}" - >"${prefix}.got"
    if ! cmp "${prefix}.expected_nw" "${prefix}.got"; then
        colordiff -u "${prefix}.expected_nw" "${prefix}.got"
    fi
}

run_test_nw_pristine_environment(){
    prefix=$1; shift
    echo "**** testing \"${prefix}\" (sh + perl `run-pristine-environment.sh perl -V:version`)"
    cat "${prefix}.input" | run-pristine-environment.sh "${normalize_args_nw}" - >"${prefix}.got"
    if ! cmp "${prefix}.expected_nw" "${prefix}.got"; then
        colordiff -u "${prefix}.expected_nw" "${prefix}.got"
    fi
}

run_test(){
    run_test_sets "$@"
    run_test_sets_pristine_environment "$@"
    run_test_nw "$@"
    run_test_nw_pristine_environment "$@"
}

run_test named-args_test1

echo all pass
