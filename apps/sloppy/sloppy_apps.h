/* apps.txt: the home's order and the ones hidden from the home screen.
 * Kept separate from sloppy.c so the file format has one small host test. */
#ifndef SLOPPY_APPS_H
#define SLOPPY_APPS_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define SL_APPS_N 20

/* Parse "SLA1\n<order ids>\n-\n<hidden ids>".  The "-" line is optional, so
 * an older file still reads.  Order is filled with every id exactly once:
 * missing ids follow in their natural order. */
static bool sl_apps_parse(const char *b, int got, uint8_t order[SL_APPS_N],
                          bool hidden[SL_APPS_N])
{
    if (got < 5 || strncmp(b, "SLA1\n", 5)) return false;
    bool seen[SL_APPS_N] = { false };
    int n = 0;
    const char *end = b + got;
    const char *q = b + 5;
    while (q < end && *q && n < SL_APPS_N)
    {
        char *next;
        long id = strtol(q, &next, 10);
        if (next == q) break;
        q = next;
        if (id < 0 || id >= SL_APPS_N || seen[id]) continue;
        seen[id] = true;
        order[n++] = (uint8_t)id;
    }
    for (int i = 0; i < SL_APPS_N; i++) if (!seen[i]) order[n++] = (uint8_t)i;

    for (int i = 0; i < SL_APPS_N; i++) hidden[i] = false;
    const char *h = strstr(b + 4, "\n-\n");
    for (q = h ? h + 3 : NULL; q && q < end && *q; )
    {
        char *next;
        long id = strtol(q, &next, 10);
        if (next == q) break;
        q = next;
        if (id >= 0 && id < SL_APPS_N) hidden[id] = true;
    }
    return true;
}

/* The inverse; returns the number of bytes written, or -1 when cap is too
 * small.  A reader that predates the "-" line stops there, as it should. */
static int sl_apps_format(char *b, size_t cap, const uint8_t order[SL_APPS_N],
                          const bool hidden[SL_APPS_N])
{
    int len = snprintf(b, cap, "SLA1\n");
    if (len < 0 || (size_t)len >= cap) return -1;
    for (int i = 0; i < SL_APPS_N; i++)
    {
        int n = snprintf(b + len, cap - (size_t)len, "%d\n", order[i]);
        if (n < 0 || (size_t)n >= cap - (size_t)len) return -1;
        len += n;
    }
    int n = snprintf(b + len, cap - (size_t)len, "-\n");
    if (n < 0 || (size_t)n >= cap - (size_t)len) return -1;
    len += n;
    for (int i = 0; i < SL_APPS_N; i++) if (hidden[i])
    {
        n = snprintf(b + len, cap - (size_t)len, "%d\n", i);
        if (n < 0 || (size_t)n >= cap - (size_t)len) return -1;
        len += n;
    }
    return len;
}

#endif
