/* The consumer's own extraction, run against files the tag reader pairs with.
 *
 * stb_ogg_picture() is copied verbatim out of sloppy_art.c by the runner: it is
 * the code that turns "albumart.pos + albumart.size" into decoded pixels, and
 * it is where an offset off by one group, or a size that stops short, actually
 * shows.  Here it is given the same thing stb_start() gives it: the file bytes
 * from albumart.pos for albumart.size bytes, page headers and all.
 *
 * Usage: ogg_picture_consumer <ogg> <jpeg>
 * Prints "ok <bytes> <w> <h>" or "FAIL <what>".
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdbool.h>
#include <unistd.h>
#include <fcntl.h>

static int failures;
#define CHECK(x) do { if (!(x)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #x); failures++; } } while (0)

#include "sloppy_consumer.inc"   /* stb_b64, stb_b64_decode, stb_ogg_picture, verbatim */

static long read_span(const char *path, long off, long size, unsigned char **out)
{
    int fd = open(path, O_RDONLY);
    if (fd < 0) return -1;
    if (lseek(fd, off, SEEK_SET) != off) { close(fd); return -1; }
    unsigned char *buf = malloc((size_t)size);
    long got = 0;
    while (buf && got < size)
    {
        ssize_t r = read(fd, buf + got, (size_t)(size - got));
        if (r <= 0) break;
        got += r;
    }
    close(fd);
    *out = buf;
    return got;
}

/* stb_start() with ogg_b64: back up a little, read size+back, lift the picture */
static long consumer_decode(const char *path, long off, long size, unsigned char **out)
{
    long back = off < STB_OGG_BACK ? off : STB_OGG_BACK;
    off -= back;
    size += back;
    unsigned char *buf;
    long got = read_span(path, off, size, &buf);
    if (got != size) { free(buf); return -1; }
    long n = size;
    if (!stb_ogg_picture(buf, &n)) { free(buf); return -1; }
    *out = buf;
    return n;
}

static int jpeg_size(const unsigned char *b, long n)
{
    if (n < 4 || b[0] != 0xff || b[1] != 0xd8 || b[2] != 0xff) return -1;
    long i = 2;
    while (i + 4 <= n)
    {
        if (b[i] != 0xff) return -1;
        int m = b[i + 1];
        if (m == 0xd9) return 0;
        int len = (b[i + 2] << 8) | b[i + 3];
        if (m == 0xda) return 0;                    /* scan starts: whatever follows is entropy */
        i += 2 + len;
    }
    return 0;
}

int main(int argc, char **argv)
{
    if (argc < 5)
    {
        fprintf(stderr, "usage: %s <ogg> <jpeg> <pos> <size>\n", argv[0]);
        return 2;
    }
    const char *ogg = argv[1], *jpeg = argv[2];
    long pos = strtol(argv[3], NULL, 10), size = strtol(argv[4], NULL, 10);
    unsigned char *pic = NULL;
    long n = consumer_decode(ogg, pos, size, &pic);
    unsigned char *want = NULL;
    long wlen = read_span(jpeg, 0, 1 << 22, &want);

    CHECK(n > 0);
    CHECK(want != NULL);
    if (n > 0 && want)
    {
        /* the consumer finds the picture in the bytes the tags point at */
        CHECK(n == wlen);
        CHECK(n == wlen && memcmp(pic, want, (size_t)n) == 0);
        CHECK(jpeg_size(pic, n) == 0);
        printf("  consumer: %ld bytes decoded from pos %ld, identical to the %ld-byte JPEG\n",
               n, pos, wlen);
    }
    free(pic);
    free(want);
    if (failures) { printf("%d failure(s)\n", failures); return 1; }
    printf("ok\n");
    return 0;
}
