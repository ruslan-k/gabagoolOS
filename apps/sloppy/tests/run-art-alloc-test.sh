#!/bin/bash
# A cover that cannot be allocated degrades to "no art".
#
# stb_fit565() is taken out of sloppy_art.c rather than reimplemented: the
# point is the real function's behaviour when malloc fails, and a copy would
# only prove the copy.
set -u
cd "$(dirname "$0")/../../.."
test_dir=apps/sloppy/tests
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

python3 - apps/sloppy/sloppy_art.c "$tmp/fit565.inc" <<'PY'
import pathlib, sys
src = pathlib.Path(sys.argv[1]).read_text()
a = src.index("static uint16_t *stb_fit565(")
# the function ends at the first blank line followed by a column-0 'static'
b = src.index("\nstatic void *stb_worker(", a)
pathlib.Path(sys.argv[2]).write_text(src[a:b])
PY

gcc -O1 -std=gnu99 -Wall -Wextra -Wno-unused-parameter -I "$tmp" -I "$test_dir" \
    -o "$tmp/t" "$test_dir/art_alloc_test.c" || exit 1
"$tmp/t"
