#!/bin/sh
# Album shuffle's layout and playlist_reorder's index walk (album_shuffle_test.c),
# under AddressSanitizer and UndefinedBehaviorSanitizer when this host can link
# them; otherwise skip honestly (77) instead of pretending to be clean.
set -eu
test_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
. "$test_dir/sanflags.sh"
if ! san=$(san_link_dir); then
    echo "album-shuffle: SKIP (no sanitizer runtime for this host)"
    exit 77
fi
work=$(mktemp -d "${TMPDIR:-/tmp}/sloppy-albumshuf.XXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM
${CC:-cc} -std=gnu99 -O1 -g -Wall -Wextra -Wno-unused-function -fsanitize=address,undefined \
 $san "$test_dir/album_shuffle_test.c" -o "$work/album-shuffle-test"
"$work/album-shuffle-test"
