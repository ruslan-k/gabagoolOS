/*
 * The art job caches a decode failure (a .miss) so the same album is not
 * decoded again.  That is right for "this album has no cover", but wrong for a
 * failure the next try could outlive: no memory for the decode, no thread, a
 * read error.  Those used to be cached too, hiding art until the album's files
 * changed.
 */
#include <stdbool.h>
#include "../../../apps/sloppy/art_retry.inc"
#include <stdio.h>
#include <stdlib.h>

static int failed;
#define CHECK(cond) do { if (!(cond)) { printf("FAIL %s:%d %s\n", __FILE__, __LINE__, #cond); failed++; } } while (0)

int main(void)
{
    /* Nothing to keep: a real miss, still cached before this change. */
    CHECK(art_retry_wanted(false, false, false, false) == false);
    /* Out of memory for the decode. */
    CHECK(art_retry_wanted(true, false, false, false) == true);
    /* The decoder could not use the bytes it was given. */
    CHECK(art_retry_wanted(false, true, false, false) == true);
    /* A cover read off the card failed (I/O). */
    CHECK(art_retry_wanted(false, false, true, false) == true);
    /* Decoded, but the thumbnails could not be written. */
    CHECK(art_retry_wanted(false, false, false, true) == true);
    printf(failed ? "FAILED %d\n" : "ok\n", failed);
    return failed != 0;
}
