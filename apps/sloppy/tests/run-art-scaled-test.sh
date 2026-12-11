#!/bin/sh
# The live tiles' covers made on a thread (art_scaled_test.c): builds it with
# the current simulator's flags and runs it on an empty card folder. With
# ASAN=1, under AddressSanitizer.
set -eu
test_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/sloppy-scaled.XXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM
mkdir -p "$work/root/.rockbox"
. "$test_dir/art-test-flags.sh"
san=""
if [ "${ASAN:-0}" = 1 ]; then
    runtime=$($cc -print-file-name=libasan.so)
    [ -f "$runtime" ] || { echo "art test: SKIP (no AddressSanitizer runtime)"; exit 77; }
    san="-fsanitize=address -g"
fi
# shellcheck disable=SC2086
$cc $art_cflags $san "$test_dir/art_scaled_test.c" $art_libs -o "$work/art-scaled-test" 2> "$work/build.log" \
    || { grep -E "error" "$work/build.log" | head -20; exit 1; }
"$work/art-scaled-test" "$work/root"
