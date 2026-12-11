#!/bin/bash
# A page header claiming an Ogg version other than 0 is refused.
#
# file_read_page_header() is taken out of vorbis.c and driven on two generated
# pages that differ only in that byte.  RED on the old code (both accepted),
# GREEN now.
set -eu
cd "$(dirname "$0")/../../.."
t=apps/sloppy/tests
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

python3 "$t/ogg_version_fixture.py" "$tmp/v0.ogg"
python3 "$t/ogg_version_fixture.py" "$tmp/v1.ogg" --version 1

python3 - lib/rbcodec/metadata/vorbis.c "$tmp/hdr.inc" <<'EXTRACT'
import pathlib, sys
src = pathlib.Path(sys.argv[1]).read_text()
a = src.index('static bool within_file(')
b = src.index('/* Read an Ogg page header', a)
c = src.index('\n}\n', src.index('static bool file_read_page_header(', b)) + 3
# the test links against it, so drop the internal linkage in the copy only
pathlib.Path(sys.argv[2]).write_text(src[a:c].replace("static bool file_read_page_header(", "bool file_read_page_header(", 1))
EXTRACT

cat > "$tmp/stubs.h" <<'STUBS'
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdbool.h>
#include <unistd.h>
#include <sys/types.h>
#define MIN(a,b) ((a) < (b) ? (a) : (b))
struct ogg_file { int fd; off_t file_size; off_t packet_remaining; bool packet_ended; };
STUBS

gcc -std=c99 -g -Wall -Wno-unused-function -include "$tmp/stubs.h" \
    -o "$tmp/t" -x c "$t/ogg_version_test.c" -x c "$tmp/hdr.inc" 2>&1 | head -10
[ -x "$tmp/t" ] || { echo "FAIL: did not build"; exit 1; }
"$tmp/t" "$tmp/v0.ogg" "$tmp/v1.ogg"
