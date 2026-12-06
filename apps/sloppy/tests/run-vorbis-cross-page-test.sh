#!/bin/sh
# Cross-page Vorbis comment test against a real encoder's output.
#
# 1. build the fixture with ffmpeg/libvorbis: a 3 s tone whose TITLE is 2006
#    bytes, so the comment packet is longer than what the reader sees before
#    the packet ends;
# 2. compile the real read_vorbis_tags() out of lib/rbcodec/metadata/vorbis.c;
# 3. assert what lands in struct mp3entry;
# 4. RED check: run the same test against a copy of the source with the old
#    `len > file.packet_remaining` guard put back — it must fail, so a green
#    run cannot come from a test that never reached the bug.
set -e
cd "$(dirname "$0")/../../.."

FIXTURE=/tmp/vorbis-big.ogg
SPLIT=/tmp/vorbis-split.ogg
INC=/tmp/vorbis_tags.inc

if [ ! -f "$FIXTURE" ]; then
    long_title=$(python3 -c 'print("LongTitle " * 200)')
    ffmpeg -hide_banner -loglevel error -f lavfi -i "sine=frequency=440:duration=3" \
        -c:a libvorbis -metadata title="$long_title" -metadata ARTIST=A -y "$FIXTURE"
fi

# a comment packet that really spans pages, built from $FIXTURE. The generator
# refuses to emit anything unless it can reproduce its input byte for byte.
python3 apps/sloppy/tests/ogg_split_comment.py "$FIXTURE" --selfcheck >/dev/null
CROSS=/tmp/vorbis-cross.ogg
python3 apps/sloppy/tests/ogg_split_comment.py "$FIXTURE" "$SPLIT" --cut 3000 >/dev/null
python3 apps/sloppy/tests/ogg_split_comment.py "$FIXTURE" "$CROSS" --cut 3000 --cross >/dev/null
# malformed variants, derived from $SPLIT: a huge comment length and a file cut
# inside the comment packet. Both must yield zero tags.
python3 - "$SPLIT" <<'PY2'
import pathlib, struct, sys
d = bytearray(pathlib.Path(sys.argv[1]).read_bytes())
nseg = d[58 + 26]
body = 58 + 27 + nseg
vend = struct.unpack('<I', d[body + 7:body + 11])[0]
off = body + 11 + vend + 4
first = struct.unpack('<I', d[off:off + 4])[0]
second = off + 4 + first
struct.pack_into('<I', d, second, 0x7fffffff)
pathlib.Path('/tmp/vorbis-malformed.ogg').write_bytes(bytes(d))
pathlib.Path('/tmp/vorbis-truncated.ogg').write_bytes(bytes(d[:body + 500]))
PY2

for f in "$SPLIT" "$CROSS"; do
    ffmpeg -v error -i "$f" -f null - 2>/dev/null || {
        echo "fixture does not decode: $f"
        exit 1
    }
done

extract() {
    python3 - "$1" "$INC" <<'PY'
import pathlib, sys
src = pathlib.Path(sys.argv[1]).read_text()
def grab(start):
    a = src.index(start)
    return src[a:src.index('\n}\n', a) + 3]
frag = ''.join(grab(s) for s in (
    'static bool within_file(',
    'static bool file_read_page_header(',
    'ssize_t ogg_file_read(',
    'static bool ogg_file_skip(',
    'static bool file_read_int32(',
    'static long file_read_string(',
    'bool ogg_file_init(',
    'long read_vorbis_tags(',
))
pathlib.Path(sys.argv[2]).write_text(
    '/* Generated from lib/rbcodec/metadata/vorbis.c; not built into the player. */\n' + frag)
PY
}

cc=${CC:-gcc}
build_and_run() {
    extract "$1"
    $cc -Wall -Wextra -Wno-unused-parameter -Wno-sign-compare -O1 -std=gnu99 \
        -I apps/sloppy/tests \
        -o /tmp/vorbis_cross_page_test apps/sloppy/tests/vorbis_cross_page_test.c || return 2
    /tmp/vorbis_cross_page_test "$2"
}

build_and_run lib/rbcodec/metadata/vorbis.c "$SPLIT"
build_and_run lib/rbcodec/metadata/vorbis.c "$CROSS"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# RED 1: the old length guard dropped every tag once a comment was longer than
# the current page.
python3 - lib/rbcodec/metadata/vorbis.c "$tmp/guard.c" <<'PY2'
import pathlib, sys
src = pathlib.Path(sys.argv[1]).read_text()
old = src.replace('        if (!within_file(&file, len))\n',
                  '        if (!within_file(&file, len) || len > file.packet_remaining)\n', 1)
assert old != src, 'the length check is not in this source any more'
pathlib.Path(sys.argv[2]).write_text(old)
PY2
if build_and_run "$tmp/guard.c" "$CROSS" > "$tmp/guard.log" 2>&1; then
    echo "RED 1 FAILED: the test passes with the old length guard restored"
    cat "$tmp/guard.log"; exit 1
fi
echo "red 1 ok: old length guard -> $(grep -m1 -o 'r > 0' "$tmp/guard.log" || echo 'test failed as expected')"

# RED 2: the loop exited as soon as packet_remaining hit zero, so a tag that
# started on the next page was never read.
python3 - lib/rbcodec/metadata/vorbis.c "$tmp/loop.c" <<'PY2'
import pathlib, sys
src = pathlib.Path(sys.argv[1]).read_text()
old = src.replace('    for (i = 0; i < comment_count && comment_count > 0; i++)',
                  '    for (i = 0; i < comment_count && comment_count > 0 && file.packet_remaining > 0; i++)', 1)
assert old != src, 'the loop condition is not in this source any more'
pathlib.Path(sys.argv[2]).write_text(old)
PY2
if build_and_run "$tmp/loop.c" "$SPLIT" > "$tmp/loop.log" 2>&1; then
    echo "RED 2 FAILED: the test passes with the page-local loop exit restored"
    cat "$tmp/loop.log"; exit 1
fi
echo "red 2 ok: old loop exit -> $(grep -m1 -o 'strcmp(artist, "After the page") == 0' "$tmp/loop.log")"
