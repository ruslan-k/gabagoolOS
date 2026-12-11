/* A cover that cannot be allocated must end as "no art", not as a crash.
 *
 * stb_fit565() is copied out of sloppy_art.c by the runner and given a malloc
 * that fails.  The contract the worker relies on is narrow: NULL back, no
 * write, no crash, and the caller's out_w/out_h left alone so nothing later
 * reads them as dimensions.
 *
 * The arithmetic is checked at the same time: the allocation can only be
 * requested after narrowing to `fit`, so its size never exceeds fit*fit*2 no
 * matter how large the source image claims to be -- that is what makes the
 * missing overflow guard harmless.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <stdbool.h>

static int failures;
#define CHECK(x) do { if (!(x)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #x); failures++; } } while (0)

/* The allocation the test controls. */
static size_t last_request;
static bool deny;
static void *test_malloc(size_t n)
{
    last_request = n;
    return deny ? NULL : malloc(n);
}
#define malloc test_malloc
#include "fit565.inc"          /* stb_fit565, verbatim from sloppy_art.c */
#undef malloc

int main(void)
{
    const int fit = 240;
    const int w = 4000, h = 3000;               /* larger than any real cover */
    unsigned char *rgb = calloc((size_t)w * h * 3, 1);
    if (!rgb) { printf("FAIL: could not build the source image\n"); return 1; }
    for (size_t i = 0; i < (size_t)w * h * 3; i += 3) rgb[i] = (unsigned char)(i & 0xff);

    int ow = -7, oh = -7;                       /* sentinels: must not change on failure */

    /* 1. allocation refused: NULL, nothing written, dims untouched */
    deny = true;
    last_request = 0;
    uint16_t *out = stb_fit565(rgb, w, h, fit, &ow, &oh);
    CHECK(out == NULL);
    CHECK(ow == -7 && oh == -7);
    CHECK(last_request == 240u * 180 * 2);   /* 4000x3000 fitted in 240x240 */
    printf("  refused: requested %zu bytes, dims untouched\n", last_request);

    /* 2. the request never exceeds fit*fit*2, whatever the aspect: the image
     *    is fitted inside the grid, not scaled by its short side (which left
     *    the long side unbounded and asked for 7.6 MB for a 16666x240 cover) */
    deny = true;
    const int sizes[][2] = { {1, 1}, {240, 240}, {4000, 3000}, {30000, 30000},
                             {16666, 240}, {240, 16666}, {4000, 1} };
    for (unsigned i = 0; i < sizeof sizes / sizeof sizes[0]; i++)
    {
        ow = 0; oh = 0; last_request = 0;
        (void)stb_fit565(rgb, sizes[i][0], sizes[i][1], fit, &ow, &oh);
        CHECK(last_request <= (size_t)fit * fit * 2);
        printf("  %dx%d -> requested %zu bytes (<= %d)\n",
               sizes[i][0], sizes[i][1], last_request, fit * fit * 2);
    }

    /* 3. a small image is not upscaled and still allocates exactly w*h*2 */
    deny = false;
    ow = 0; oh = 0;
    out = stb_fit565(rgb, 10, 6, fit, &ow, &oh);
    CHECK(out != NULL);
    CHECK(ow == 10 && oh == 6);
    CHECK(last_request == 10u * 6 * 2);
    free(out);

    free(rgb);
    if (failures) { printf("%d failure(s)\n", failures); return 1; }
    printf("ok\n");
    return 0;
}
