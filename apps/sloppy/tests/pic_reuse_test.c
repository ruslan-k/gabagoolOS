/* Reusing the picture slot must not leak the worker.
 *
 * glibc keeps the stack of a finished, unjoined thread and reuses the slot, so
 * a handful of iterations looks clean: 40 leaked nothing measurable.  It is a
 * slow leak, not an immediate one, which is why the count below has to be large
 * (measured: 3000 unjoined 1 MiB-stack threads take RSS from 1.6 MB to 27 MB).
 *
 * sl_pic_start() has three ways in: a worker still running (SL_PIC_BUSY), a
 * worker finished but never polled (state 2), and a free slot.  The middle one
 * used to free the pixels and reset the state without joining, so the finished
 * thread's stack and pthread_t were lost and the next start created another on
 * top of it.
 *
 * This drives the real start/poll pair through that path repeatedly and counts
 * threads, so the leak shows up as a number that grows.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdbool.h>
#include <pthread.h>
#include <unistd.h>

static int failures;
#define CHECK(x) do { if (!(x)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #x); failures++; } } while (0)

/* the real functions, taken from sloppy_art.c by the runner */
int sl_pic_start(unsigned char *bytes, int len, int max_w, int max_h);
int sl_pic_poll(uint16_t **px, int *w, int *h, int *iw, int *ih);

static long rss_kb(void)
{
    FILE *f = fopen("/proc/self/status", "r");
    if (!f) return -1;
    char line[256];
    long n = -1;
    while (fgets(line, sizeof line, f))
        if (!strncmp(line, "VmRSS:", 6)) { n = atol(line + 6); break; }
    fclose(f);
    return n;
}

static int thread_count(void)
{
    FILE *f = fopen("/proc/self/status", "r");
    if (!f) return -1;
    char line[256];
    int n = -1;
    while (fgets(line, sizeof line, f))
        if (!strncmp(line, "Threads:", 8)) { n = atoi(line + 8); break; }
    fclose(f);
    return n;
}

/* a valid 2x2 PNG, so stbi_info_from_memory accepts it */
/* a valid 2x2 PNG (CRCs checked), so stbi_info_from_memory accepts it */
static const unsigned char png_2x2[] = {
    0x89,0x50,0x4e,0x47,0x0d,0x0a,0x1a,0x0a,0x00,0x00,0x00,0x0d,0x49,0x48,0x44,0x52,
    0x00,0x00,0x00,0x02,0x00,0x00,0x00,0x02,0x08,0x02,0x00,0x00,0x00,0xfd,0xd4,0x9a,
    0x73,0x00,0x00,0x00,0x10,0x49,0x44,0x41,0x54,0x78,0x9c,0x63,0xf8,0xcf,0xc0,0x00,
    0x44,0x0c,0x10,0x0a,0x00,0x1f,0xee,0x03,0xfd,0x8b,0x5f,0x14,0xd4,0x00,0x00,0x00,
    0x00,0x49,0x45,0x4e,0x44,0xae,0x42,0x60,0x82,
};

static unsigned char *copy_png(void)
{
    unsigned char *b = malloc(sizeof png_2x2);
    if (b) memcpy(b, png_2x2, sizeof png_2x2);
    return b;
}

int main(void)
{
    int w, h, iw, ih;
    uint16_t *px;

    /* 1. the honest path: start, poll, repeat.  Thread count must come back. */
    for (int i = 0; i < 3; i++) {
        int rc = sl_pic_start(copy_png(), (int)sizeof png_2x2, 8, 8);
        CHECK(rc == 1);                  /* SL_PIC_STARTED */
        if (rc != 1) { printf("  start returned %d\n", rc); break; }
        int p = 0;
        while ((p = sl_pic_poll(&px, &w, &h, &iw, &ih)) == 0) usleep(1000);
        CHECK(p == 1);
        free(px);
    }

    /* 2. the leak path: start, let it finish, start again without polling. */
    sleep(1);                            /* the slot is free again */
    int before = thread_count();
    long rss0 = rss_kb();
    if (before < 0 || rss0 < 0) { printf("FAIL: cannot read /proc/self/status\n"); return 1; }

    for (int i = 0; i < 1500; i++) {
        int rc = sl_pic_start(copy_png(), (int)sizeof png_2x2, 8, 8);
        if (rc == 2) { usleep(1000); i--; continue; }   /* SL_PIC_BUSY: retry */
        if (rc != 1) break;
        /* give the worker time to finish, then never poll it */
        usleep(2000);
    }
    int after = thread_count();
    long rss1 = rss_kb();
    printf("  after 1500 unpolled starts: threads %d -> %d, RSS %ld -> %ld kB\n",
           before, after, rss0, rss1);
    CHECK(after <= before + 1);          /* one worker may still be finishing */
    /* Each unpolled worker keeps its stack.  Allow a generous margin over the
     * noise measured on a clean run; the old code grew by megabytes. */
    CHECK(rss1 - rss0 < 1024);

    if (failures) { printf("%d failure(s)\n", failures); return 1; }
    printf("ok\n");
    return 0;
}
