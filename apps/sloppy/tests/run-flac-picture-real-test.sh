#!/bin/bash
# A real FLAC with a real JPEG inside it, through the real parser.
#
# The other FLAC test builds its blocks by hand, so it proves the parser's
# arithmetic and not that it reads what an encoder writes.  This one asks ffmpeg
# for a FLAC with an attached_pic, walks the metadata headers the way
# metadata.c does, and hands the PICTURE block to parse_flac_album_art().
#
# The check that matters: the image length the block declares must be the number
# of bytes actually present after the picture's start offset.  A test that
# writes a short block and declares it long would pass a parser that trusts the
# declaration, which is the bug class here.
set -eu
cd "$(dirname "$0")/../../.."
t=apps/sloppy/tests
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

command -v ffmpeg >/dev/null || { echo "skip: no ffmpeg"; exit 77; }

ffmpeg -loglevel error -f lavfi -i "sine=f=440:d=1" -c:a flac -y "$tmp/a.flac"
ffmpeg -loglevel error -f lavfi -i "color=c=red:s=300x300:d=1" -frames:v 1 \
       -y "$tmp/c.jpg"
ffmpeg -loglevel error -i "$tmp/a.flac" -i "$tmp/c.jpg" -map 0:a -map 1:v \
       -c:a copy -c:v copy -disposition:v attached_pic -y "$tmp/w.flac"

python3 - "$tmp/w.flac" "$tmp/pic.bin" <<'EXTRACT'
import pathlib, sys
d = pathlib.Path(sys.argv[1]).read_bytes()
p = 4
block = None
while p + 4 <= len(d):
    h = d[p]; ln = int.from_bytes(d[p+1:p+4], 'big')
    if (h & 0x7f) == 6:
        block = d[p+4:p+4+ln]; break
    if h & 0x80: break
    p += 4 + ln
if block is None:
    sys.exit('no PICTURE block in the generated file')
pathlib.Path(sys.argv[2]).write_bytes(block)
EXTRACT

python3 - lib/rbcodec/metadata/flac.c "$tmp/parser.inc" <<'EXTRACT'
import pathlib, sys
src = pathlib.Path(sys.argv[1]).read_text()
a = src.index('bool parse_flac_album_art(')
b = src.index('\n}\n', a) + 3
pathlib.Path(sys.argv[2]).write_text("""#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdbool.h>
enum mp3_aa_type { AA_TYPE_UNKNOWN, AA_TYPE_JPG, AA_TYPE_PNG, AA_TYPE_JPEG = AA_TYPE_JPG };
static unsigned long get_long_be(const unsigned char *b)
{ return ((unsigned long)b[0]<<24)|((unsigned long)b[1]<<16)|((unsigned long)b[2]<<8)|b[3]; }
#define logf(...) do {} while (0)
""" + src[a:b])
EXTRACT

cat > "$tmp/t.c" <<'C'
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdbool.h>
bool parse_flac_album_art(unsigned char *buf, int bytes_read,
                          enum mp3_aa_type *type, int *pos);
int main(int argc, char **argv)
{
    FILE *f = fopen(argv[1], "rb");
    static unsigned char b[1 << 20];
    int n = (int)fread(b, 1, sizeof b, f); fclose(f);
    enum mp3_aa_type type = AA_TYPE_UNKNOWN; int pos = 0;
    if (!parse_flac_album_art(b, n, &type, &pos)) { printf("FAIL: real block refused\n"); return 1; }
    if (type != AA_TYPE_JPEG) { printf("FAIL: type %d\n", type); return 1; }
    unsigned long len = ((unsigned long)b[pos]<<24)|((unsigned long)b[pos+1]<<16)
                      | ((unsigned long)b[pos+2]<<8)|b[pos+3];
    int have = n - (pos + 4);
    if (len != (unsigned long)have) {
        printf("FAIL: block declares %lu image bytes, %d present\n", len, have);
        return 1;
    }
    if (b[pos+4] != 0xff || b[pos+5] != 0xd8) { printf("FAIL: not a JPEG at %d\n", pos+4); return 1; }
    printf("ok: %lu image bytes at %d, JPEG SOI\n", len, pos + 4);
    return 0;
}
C

gcc -std=c99 -g -Wall -Wno-unused-function -include "$tmp/parser.inc" -o "$tmp/t" "$tmp/t.c" 2>&1 | head -5
"$tmp/t" "$tmp/pic.bin"
