/* A page header with a stream version other than 0 must be refused.
 *
 * file_read_page_header() is the gate every Ogg tag read goes through.  It
 * checked the capture pattern ("OggS") and then trusted the rest of the header,
 * so a file declaring structure version 1 was parsed as version 0.  This drives
 * the real function on two generated pages that differ in that one byte.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdbool.h>
#include <unistd.h>
#include <fcntl.h>
#include <sys/types.h>

static int failures;
#define CHECK(x) do { if (!(x)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #x); failures++; } } while (0)

/* the real function, lifted from vorbis.c by the runner */
bool file_read_page_header(struct ogg_file *file);

static bool try_file(const char *path)
{
    struct ogg_file f;
    memset(&f, 0, sizeof f);
    f.fd = open(path, O_RDONLY);
    if (f.fd < 0) { printf("FAIL: cannot open %s\n", path); failures++; return false; }
    f.file_size = lseek(f.fd, 0, SEEK_END);
    lseek(f.fd, 0, SEEK_SET);
    bool ok = file_read_page_header(&f);
    close(f.fd);
    return ok;
}

int main(int argc, char **argv)
{
    if (argc != 3) { printf("usage: %s <v0.ogg> <v1.ogg>\n", argv[0]); return 2; }

    CHECK(try_file(argv[1]) == true);       /* version 0: a normal page */
    CHECK(try_file(argv[2]) == false);      /* version 1: refused */

    if (failures) { printf("%d failure(s)\n", failures); return 1; }
    printf("ok\n");
    return 0;
}
