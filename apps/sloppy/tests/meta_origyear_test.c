#include <stdio.h>
#include <string.h>
#include "metadata.h"
#include "metadata_common.h"

/* parse_tag mutates its value buffer, so hand it a copy. */
static void parse(struct mp3entry *id3, const char *name, const char *value)
{
    char v[64];
    strncpy(v, value, sizeof v - 1);
    v[sizeof v - 1] = 0;
    parse_tag(name, v, id3, NULL, 0, 0);
}

int main(void)
{
    struct mp3entry a = {0};
    parse(&a, "originaldate", "1991-05-02");
    if (a.original_year != 1991) { printf("FAIL originaldate -> %d\n", a.original_year); return 1; }

    parse(&a, "originalyear", "1988");
    if (a.original_year != 1991) { printf("FAIL second tag won: %d\n", a.original_year); return 1; }

    struct mp3entry b = {0};
    parse(&b, "ORIGINALDATE", "2001");
    if (b.original_year != 2001) { printf("FAIL case -> %d\n", b.original_year); return 1; }

    struct mp3entry c = {0};
    parse(&c, "originaldate", "not a year");
    if (c.original_year != 0) { printf("FAIL junk -> %d\n", c.original_year); return 1; }

    puts("meta-origyear: ok");
    return 0;
}
