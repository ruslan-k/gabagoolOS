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

# Two files carrying a real JPEG as a FLAC picture block in a Vorbis comment:
# one whose declared length names 32 extra bytes that are not there. The JPEG
# is 12 KiB, which exceeds the comment reader's 256-byte value buffer, so the
# reader never sees the whole block and must still decline a lying length.
# The picture's first byte lands at 69 + size bytes into the decoded block, so
# a JPEG whose size is not a multiple of three starts mid-base64-group: the
# offset the reader stores is then group-aligned and the two leading bytes are
# only found because the consumer backs up.  Trim to that residue so the
# fixture proves the case rather than assuming it.
# Two covers: one trimmed to start two bytes into a base64 group (the
# mid-group case), and one larger than id3->path can hold (48 KiB), which must
# still be announced -- its bytes are read by the consumer from the file, not
# by the tag reader.
PIC=/tmp/vorbis-cover.jpg
[ -f "$PIC" ] || ffmpeg -hide_banner -loglevel error -f lavfi -i \
    "testsrc=size=32x32:rate=1:duration=1" -frames:v 1 -q:v 30 -y "$PIC"
python3 - "$PIC" "${PIC%.jpg}-trim.jpg" <<'PY'
import pathlib, sys
d = pathlib.Path(sys.argv[1]).read_bytes()
end = d.rfind(b"\xff\xd9")
if end < 100:
    raise SystemExit("%s: not a JPEG with an EOI marker" % sys.argv[1])
size = end + 2
while size % 3 != 1:      # 69 + size must be 2 mod 3
    size -= 1
pathlib.Path(sys.argv[2]).write_bytes(d[:size])
PY
PIC="${PIC%.jpg}-trim.jpg"
BIG=/tmp/vorbis-cover-big.jpg
[ -f "$BIG" ] || ffmpeg -hide_banner -loglevel error -f lavfi -i \
    "testsrc=size=600x600:rate=1:duration=1" -frames:v 1 -q:v 2 -y "$BIG"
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
# the base64 table and the debug macro the decoder body needs
tail = src[:src.index('size_t base64_decode(')]
_start = tail.rindex('#define B64_START_CHAR')
tail = tail[_start:]
flac = pathlib.Path('lib/rbcodec/metadata/flac.c').read_text()
def grab(start, text=None):
    text = text if text is not None else src
    a = text.index(start)
    return text[a:text.index(chr(10) + '}' + chr(10), a) + 3]
parts = [grab(s) for s in (
    'static bool within_file(',
    'static bool file_read_page_header(',
    'ssize_t ogg_file_read(',
    'static bool ogg_file_skip(',
    'static bool file_read_int32(',
    'static long file_read_string(',
    'bool ogg_file_init(',
    'size_t base64_decode(',
    'size_t base64_encoded_size(',
)]
parts.insert(0, tail)
parts.append(grab('bool parse_flac_album_art(', flac))
parts.append(grab('long read_vorbis_tags('))
pathlib.Path(sys.argv[2]).write_text(
    '/* Generated from lib/rbcodec/metadata/vorbis.c and flac.c; not built into the player. */' + chr(10)
    + ''.join(parts))
PY
}

cc=${CC:-gcc}
build_and_run() {
    extract "$1"
    $cc -Wall -Wextra -Wno-unused-parameter -Wno-sign-compare -Wno-pointer-sign -O1 -std=gnu99 \
        -I apps/sloppy/tests \
        -o /tmp/vorbis_cross_page_test apps/sloppy/tests/vorbis_cross_page_test.c || return 2
    VORBIS_PIC=${VORBIS_PIC:-/tmp/vorbis-picture.ogg} \
    VORBIS_PIC_LIE=${VORBIS_PIC_LIE:-/tmp/vorbis-picture-lie.ogg} \
        /tmp/vorbis_cross_page_test "$2"
}

python3 apps/sloppy/tests/ogg_picture_fixture.py "$CROSS" /tmp/vorbis-picture.ogg \
    --jpeg "$PIC" --pages 2 >/dev/null
# a small cover whose block claims 32 bytes it does not carry: the total still
# fits the command, so only the arithmetic can catch it
# The lie has to be larger than the comment can hold, or the bytes really are
# there and the block is honest.  The small cover's block needs 748 letters of
# a 796-letter comment, so a few extra bytes still fit -- only a declaration
# past the comment's end is a lie.  Two sizes, both past it.
python3 apps/sloppy/tests/ogg_picture_fixture.py "$CROSS" /tmp/vorbis-picture-lie3.ogg \
    --jpeg "$PIC" --pages 4 --lie 600 >/dev/null
python3 apps/sloppy/tests/ogg_picture_fixture.py "$CROSS" /tmp/vorbis-picture-lie.ogg \
    --jpeg "$PIC" --pages 4 --lie 4000 >/dev/null
python3 apps/sloppy/tests/ogg_picture_fixture.py "$CROSS" /tmp/vorbis-picture-big.ogg \
    --jpeg "$BIG" --pages 6 >/dev/null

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


# RED 3: without the picture's declared length checked against the comment it
# sits in, a block that promises more bytes than exist is announced as a cover
# whose pixels are whatever follows it in the file.
python3 - lib/rbcodec/metadata/vorbis.c "$tmp/pic.c" <<'PY2'
import pathlib, re, sys
src = pathlib.Path(sys.argv[1]).read_text()
m = re.search(r"if \(pic_size > 0\n\s*&& 4 \* \(\(\(uint64_t\)picframe_pos \+ 4 \+ \(uint64_t\)pic_size \+ 2\) / 3\)\n\s*<= \(uint64_t\)len\)", src)
assert m, "the picture size check is not in this source any more"
pathlib.Path(sys.argv[2]).write_text(src[:m.start()] + "if (pic_size >= 0)" + src[m.end():])
PY2
if build_and_run "$tmp/pic.c" "$CROSS" > "$tmp/pic.log" 2>&1; then
    echo "RED 3 FAILED: a lying picture length is still accepted"
    cat "$tmp/pic.log"; exit 1
fi
echo "red 3 ok: unchecked picture length -> $(grep -m1 -o 'has_embedded_albumart == false' "$tmp/pic.log" || echo 'test failed as expected')"
