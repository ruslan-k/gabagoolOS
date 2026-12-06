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
python3 apps/sloppy/tests/ogg_split_comment.py "$FIXTURE" "$SPLIT" --cut 3000 >/dev/null
ffmpeg -v error -i "$SPLIT" -f null - 2>/dev/null || {
    echo "fixture does not decode: $SPLIT"
    exit 1
}

extract() {
    python3 - "$1" "$INC" <<'PY'
import pathlib, sys
src = pathlib.Path(sys.argv[1]).read_text()
def grab(start):
    a = src.index(start)
    return src[a:src.index('\n}\n', a) + 3]
frag = ''.join(grab(s) for s in (
    'static bool file_read_page_header(',
    'ssize_t ogg_file_read(',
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
        -o /tmp/vorbis_cross_page_test apps/sloppy/tests/vorbis_cross_page_test.c
    /tmp/vorbis_cross_page_test "$SPLIT"
}

build_and_run lib/rbcodec/metadata/vorbis.c

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
python3 - lib/rbcodec/metadata/vorbis.c "$tmp/vorbis.c" <<'PY'
import pathlib, sys
src = pathlib.Path(sys.argv[1]).read_text()
old = src.replace('        if (len < 0)\n',
                  '        if (len < 0 || len > file.packet_remaining)\n', 1)
assert old != src, 'the old guard is not in this source any more'
pathlib.Path(sys.argv[2]).write_text(old)
PY
if build_and_run "$tmp/vorbis.c" > "$tmp/red.log" 2>&1; then
    echo "RED CHECK FAILED: the test passes with the bug restored"
    cat "$tmp/red.log"
    exit 1
fi
echo "red check ok: the old guard fails the test"
echo "  with the old guard: $(grep -m1 FAIL "$tmp/red.log" || echo 'no FAIL line')"
