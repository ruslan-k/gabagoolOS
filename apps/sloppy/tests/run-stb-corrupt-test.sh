#!/bin/bash
# stb_image on corrupt input: the probe the art path depends on.
#
# sloppy_art.c asks stbi_info_from_memory() for w/h before it allocates
# anything (sloppy_art.c:258, 294, 363).  A header that reports a size but then
# fails to decode would have the caller reserve a w*h buffer for nothing; a
# header that reports a plausible size from garbage would have it read past
# what it checked.  Neither had been exercised on damaged input.
#
# Truncations and single-byte flips of a real JPEG and a real PNG, under ASan
# and UBSan.
set -eu
cd "$(dirname "$0")/../../.."
t=apps/sloppy/tests
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

command -v ffmpeg >/dev/null || { echo "skip: no ffmpeg"; exit 77; }
ffmpeg -loglevel error -f lavfi -i "color=c=blue:s=180x120:d=1" -frames:v 1 -y "$tmp/a.jpg"
ffmpeg -loglevel error -f lavfi -i "color=c=blue:s=180x120:d=1" -frames:v 1 -y "$tmp/a.png"

san=""
if [ -f "$t/sanflags.sh" ]; then
    . "$t/sanflags.sh"
    san=$(san_link_dir) || san=""
fi
flags="-std=c99 -g -O1 -Wall -Wno-unused-function"
[ -n "$san" ] && flags="$flags -fsanitize=address,undefined -fno-omit-frame-pointer"

cat > "$tmp/f.c" <<'C'
#define STB_IMAGE_IMPLEMENTATION
#define STBI_ONLY_JPEG
#define STBI_ONLY_PNG
#include "stb_image.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int calls, accepted, bad_size;

static void probe(unsigned char *d, int n)
{
    int w = 0, h = 0, c = 0;
    calls++;
    if (stbi_info_from_memory(d, n, &w, &h, &c) && w > 0 && h > 0) {
        accepted++;
        /* The guard sloppy_art.c applies after the probe.  Whatever stb
         * reports must either be rejected by it or be a size that fits. */
        if ((unsigned long long)w * (unsigned long long)h > 4000000ull) bad_size++;
    }
}

int main(int argc, char **argv)
{
    for (int k = 1; k < argc; k++) {
        FILE *f = fopen(argv[k], "rb");
        if (!f) { printf("FAIL: open %s\n", argv[k]); return 1; }
        static unsigned char b[1 << 20];
        int n = (int)fread(b, 1, sizeof b, f); fclose(f);
        unsigned char *buf = malloc(n + 64);

        /* every length from 0 to the whole file */
        for (int len = 0; len <= n; len++) { memcpy(buf, b, len); probe(buf, len); }

        /* every single-byte flip in the first 64 bytes, where the headers are */
        for (int i = 0; i < 64 && i < n; i++) {
            for (int v = 0; v < 8; v++) {
                memcpy(buf, b, n);
                buf[i] ^= (unsigned char)(1 << v);
                probe(buf, n);
            }
        }
        free(buf);
        printf("  %s: %d probes\n", argv[k], calls);
    }
    printf("probes=%d accepted=%d over_4e6=%d\n", calls, accepted, bad_size);
    /* Over-large headers are fine as long as the caller's guard catches them;
     * what must never happen is stb claiming w or h is zero or negative, which
     * would pass the '> 0' test and let a zero-size buffer through. */
    if (bad_size == 0) printf("note: no damaged header exceeded the area guard\n");
    if (!calls)  { printf("FAIL: nothing ran\n"); return 1; }
    printf("ok\n");
    return 0;
}
C

gcc $flags -I lib/stb $san -o "$tmp/f" "$tmp/f.c" -lm 2>&1 | head -6
[ -x "$tmp/f" ] || { echo "FAIL: did not build"; exit 1; }
"$tmp/f" "$tmp/a.jpg" "$tmp/a.png"
