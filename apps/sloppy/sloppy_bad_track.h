#ifndef SLOPPY_BAD_TRACK_H
#define SLOPPY_BAD_TRACK_H
/* Track-scoped decoder-error watchdog. Kept free of Rockbox headers so the
 * track-change and short-track rules can be tested on the host. */
#include <stdbool.h>
#include <stdio.h>
#include <string.h>

struct sl_bad_track_state {
    unsigned seen_errors;
    unsigned fails;
    char path[256];
};

static bool sl_bad_track_update(struct sl_bad_track_state *s, bool playing,
                                const char *path, unsigned errors,
                                unsigned elapsed, unsigned length)
{
    path = path ? path : "";
    if (strcmp(s->path, path) != 0) {
        snprintf(s->path, sizeof s->path, "%s", path);
        s->fails = 0;               /* a skip or a queue change is not a failure */
    }
    if (!playing) {
        s->fails = 0;
        s->seen_errors = errors;    /* errors while stopped are not this play */
        return false;
    }
    if (errors != s->seen_errors) {
        unsigned n = errors >= s->seen_errors ? errors - s->seen_errors : errors;
        s->seen_errors = errors;
        s->fails += n > 3 ? 3 : n;
    }
    /* A short file can finish before the 3 s mark; reaching half of it is
     * still proof that the decoder read real audio. */
    if (elapsed > 3000 || (length && length <= 3000 && elapsed > length / 2))
        s->fails = 0;
    return s->fails >= 3;
}

#endif
