#!/bin/sh
# Album shuffle's layout and playlist_reorder's index walk (album_shuffle_test.c),
# under AddressSanitizer and UndefinedBehaviorSanitizer.
set -eu
test_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/sloppy-albumshuf.XXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM
${CC:-cc} -std=gnu99 -O1 -g -Wall -Wextra -Wno-unused-function -fsanitize=address,undefined \
 "$test_dir/album_shuffle_test.c" -o "$work/album-shuffle-test"
"$work/album-shuffle-test"
