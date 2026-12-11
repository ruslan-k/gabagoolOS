/*
 * base64_decode() from lib/rbcodec/metadata/vorbis.c, the Ogg cover path.
 * The real function is included verbatim; only the table and B64_START_CHAR
 * are pre-defined here (they live in the same file above it).
 */
#include <stdio.h>
#include <string.h>
#include <stddef.h>

#define B64_START_CHAR '+'
#define ARRAYLEN(a) (sizeof(a) / sizeof((a)[0]))
#define DEBUGF(...) ((void)0)

static const signed char b64_codes[] =
{
    62, -1, -1, -1, 63,
    52, 53, 54, 55, 56, 57, 58, 59, 60, 61, -1, -1, -1, -2, -1, -1,
    -1,  0,  1,  2,  3,  4,  5,  6,  7,  8,  9, 10, 11, 12, 13, 14,
    15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, -1, -1, -1, -1, -1,
    -1, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 40,
    41, 42, 43, 44, 45, 46, 47, 48, 49, 50, 51
};

#include "base64_decode.inc"

static int failed;
#define CHECK(c) do { if (!(c)) { printf("FAIL %d %s\n", __LINE__, #c); failed++; } } while (0)

int main(void)
{
    unsigned char out[64];

    /* "TWFu" -> "Man" */
    CHECK(base64_decode("TWFu", 4, out) == 3 && memcmp(out, "Man", 3) == 0);
    /* "TQ==" -> "M" */
    CHECK(base64_decode("TQ==", 4, out) == 1 && out[0] == 'M');
    /* Two groups in a row must not carry bits over. */
    CHECK(base64_decode("TWFuTWFu", 8, out) == 6 && memcmp(out, "ManMan", 6) == 0);
    /* A byte below '+' used to index outside the table. */
    CHECK(base64_decode("\x01\x02\x03\x04", 4, out) == 0);
    /* A byte above 'z' likewise. */
    CHECK(base64_decode("\x80\xff\xfe\xfd", 4, out) == 0);
    /* Garbage after valid data stops there, keeping what was decoded. */
    CHECK(base64_decode("TWFu \x01", 6, out) == 3);

    printf(failed ? "FAILED %d\n" : "ok\n", failed);
    return failed != 0;
}
