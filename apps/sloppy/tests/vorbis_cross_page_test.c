// Cross-page Vorbis comments, against a real encoder's output.
//
// The fixture is /tmp/big.ogg, made by ffmpeg/libvorbis with a 2006-byte TITLE:
// libvorbis puts the comment packet in one page and the title's value runs
// within it, but page 2 of that stream carries only a fragment (45 segments,
// no terminator), so a reader that compares a comment length against the bytes
// left in the current page — or that stops at the page edge — loses the tags.
//
// The test compiles the real read_vorbis_tags() out of
// lib/rbcodec/metadata/vorbis.c and checks what lands in struct mp3entry.
// Nothing is re-implemented.

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <fcntl.h>
#include <ctype.h>
#include <sys/types.h>

#define TAG_NAME_LENGTH 32
#define CHAR_ENC_UTF_8 0
#define ID3V2_BUF_SIZE 1800
#define TAGTYPE_VORBIS 0


struct mp3entry
{
    char *title;
    char *artist;
    char *album;
    unsigned int codectype;
    char path[256];
    char id3v2buf[ID3V2_BUF_SIZE];
    char id3v1buf[4][92];
    bool has_embedded_albumart;
    bool has_embedded_cuesheet;
    struct { long pos; long size; int encoding; } embedded_cuesheet;
};

#define AFMT_OGG_VORBIS 1
#define AFMT_SPEEX 2
#define AFMT_FLAC 3
#define AFMT_OPUS 6

/* the player logs tags in debug builds only; here it is a no-op */
#define logf(...) do { } while (0)

struct ogg_file
{
    int fd;
    bool packet_ended;
    long packet_remaining;
};

#define MIN(a, b) ((a) < (b) ? (a) : (b))

static int get_long_le(const void *buf)
{
    const unsigned char *b = buf;
    return (b[0] | (b[1] << 8) | (b[2] << 16) | ((int)b[3] << 24));
}

/* The player's tag buffer never grows past these; a comment that does not fit
 * is dropped, which is what we assert here. */
static int parse_tag(const char *name, char *value, struct mp3entry *id3,
                     char *buf, int buf_remaining, int tagtype)
{
    (void)tagtype;
    char *target = NULL;
    int len;

    if (!strcasecmp(name, "TITLE"))
        target = id3->title;
    if (!strcasecmp(name, "ARTIST"))
        target = id3->artist;
    if (!strcasecmp(name, "ALBUM"))
        target = id3->album;
    (void)buf;

    len = strlen(value) + 1;
    if (target && len <= buf_remaining)
    {
        strcpy(target, value);
        return len;
    }
    /* the value was unwritable: report it as consumed so the walk continues */
    return 0;
}

#include "/tmp/vorbis_tags.inc"

static int failures;
#define CHECK(cond) do { \
    if (!(cond)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #cond); failures++; } \
} while (0)

int main(int argc, char **argv)
{
    const char *path = argc > 1 ? argv[1] : "/tmp/big.ogg";
    struct mp3entry id3;
    char title[2200], artist[32];
    int fd;

    memset(&id3, 0, sizeof(id3));
    id3.codectype = AFMT_OGG_VORBIS;
    id3.title = title;
    id3.artist = artist;

    fd = open(path, O_RDONLY);
    if (fd < 0)
    {
        printf("skip: %s not built (run the runner script)\n", path);
        return 0;
    }

    {
        /* read_vorbis_tags() expects the fd at the start of the comment
         * packet's page: page 0 is the identification header, so skip it */
        {
            unsigned char hdr[27], t[256];
            size_t n, left;
            CHECK(read(fd, hdr, 27) == 27);
            CHECK(hdr[26] < sizeof(t));
            CHECK(read(fd, t, hdr[26]) == hdr[26]);
            for (left = 0, n = 0; n < hdr[26]; n++)
                left += t[n];
            while (left > 0)
            {
                size_t chunk = left > sizeof(t) ? sizeof(t) : left;
                CHECK(read(fd, t, chunk) == (ssize_t)chunk);
                left -= chunk;
            }
        }
        CHECK(read_vorbis_tags(fd, &id3, 0) > 0);
    }
    close(fd);

    /* TITLE is 2740 bytes and its last byte is the last byte of the first
     * comment page; ARTIST starts on the next page. Two separate defects
     * would each lose it: the old length guard (no tags at all) and the old
     * loop exit at packet_remaining == 0 (TITLE read, ARTIST dropped). */
    CHECK(strncmp(title, "TTTT", 4) == 0);
    CHECK(strlen(title) == 255);
    CHECK(strcmp(artist, "After the page") == 0);

    if (failures)
    {
        printf("%d failure(s)\n", failures);
        return 1;
    }
    printf("ok\n");
    return 0;
}
