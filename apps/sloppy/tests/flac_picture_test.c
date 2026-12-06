/*
 * flac.c's PICTURE block parser: the header path that runs before any cover
 * code.  The real function is included verbatim from flac_picture.inc, with a
 * stub for logf().  A malformed block must return false, never walk the buffer
 * past the bytes read.
 */
#include <stdio.h>
#include <string.h>
#include <stdbool.h>
#include <stdint.h>

#define HAVE_ALBUMART
enum mp3_aa_type { AA_TYPE_UNKNOWN, AA_TYPE_JPG, AA_TYPE_PNG };
static void hst_logf(const char *f, ...) { (void)f; }
#define logf(f, ...) hst_logf(f)
#define get_long_be(b) ((int32_t)(((uint32_t)(b)[0] << 24) | ((uint32_t)(b)[1] << 16) | ((uint32_t)(b)[2] << 8) | (uint32_t)(b)[3]))
#define MIN(a, b) ((a) < (b) ? (a) : (b))

#include "flac_picture.inc"

static int failed;
#define CHECK(c) do { if (!(c)) { printf("FAIL %d %s\n", __LINE__, #c); failed++; } } while (0)
static void put32(unsigned char *p, uint32_t v)
{ p[0] = v >> 24; p[1] = v >> 16; p[2] = v >> 8; p[3] = v; }

int main(void)
{
    unsigned char buf[256];
    enum mp3_aa_type type;
    int pos;

    /* jpeg, no description: 4 type + 4 len + 10 mime + 4 len + 16 = 38. */
    memset(buf, 0, sizeof buf);
    put32(buf + 4, 10);
    memcpy(buf + 8, "image/jpeg", 10);
    CHECK(parse_flac_album_art(buf, 100, &type, &pos) == true);
    CHECK(type == AA_TYPE_JPG);
    CHECK(pos == 38);

    /* Truncated before the mime length. */
    CHECK(parse_flac_album_art(buf, 5, &type, &pos) == false);
    CHECK(type == AA_TYPE_UNKNOWN);

    /* A mime length past what was read (the old over-read). */
    memset(buf, 0, sizeof buf);
    put32(buf + 4, 0x7f000000);
    CHECK(parse_flac_album_art(buf, 16, &type, &pos) == false);

    /* Description length past the end. */
    memset(buf, 0, sizeof buf);
    put32(buf + 4, 10);
    memcpy(buf + 8, "image/png\0", 10);
    put32(buf + 20, 0x7f000000);
    CHECK(parse_flac_album_art(buf, 40, &type, &pos) == false);

    /* png: the MIME is stored with no padding, so the description is at 17. */
    memset(buf, 0, sizeof buf);
    put32(buf + 4, 9);
    memcpy(buf + 8, "image/png", 9);
    put32(buf + 20, 0);
    put32(buf + 33, 10);
    CHECK(parse_flac_album_art(buf, 60, &type, &pos) == true);
    CHECK(type == AA_TYPE_PNG);
    CHECK(pos == 37); /* 4 + 4 + 9 + 4 + 16 */

    /* A description of 5 bytes pushes the size field along by 5. */
    memset(buf, 0, sizeof buf);
    put32(buf + 4, 10);
    memcpy(buf + 8, "image/jpeg", 10);
    put32(buf + 18, 5);
    memcpy(buf + 22, "desc!", 5);
    CHECK(parse_flac_album_art(buf, 80, &type, &pos) == true);
    CHECK(pos == 43);

    /* A huge description must be refused, not overflow the offset. */
    memset(buf, 0, sizeof buf);
    put32(buf + 4, 10);
    memcpy(buf + 8, "image/jpeg", 10);
    put32(buf + 18, 0x7fffffff);
    CHECK(parse_flac_album_art(buf, 80, &type, &pos) == false);

    /* A huge MIME length must be refused too. */
    memset(buf, 0, sizeof buf);
    put32(buf + 4, 0x7fffffff);
    CHECK(parse_flac_album_art(buf, 80, &type, &pos) == false);

    /* Unknown but sane mime: parsed, type stays UNKNOWN. */
    memset(buf, 0, sizeof buf);
    put32(buf + 4, 10);
    memcpy(buf + 8, "image/gif\0", 10);
    CHECK(parse_flac_album_art(buf, 60, &type, &pos) == true);
    CHECK(type == AA_TYPE_UNKNOWN);

    printf(failed ? "FAILED %d\n" : "ok\n", failed);
    return failed != 0;
}
