/*
 * The UI waits for a background cover decode only so long.  A card that has
 * stopped answering must cost the cover, not the interface: past the wait the
 * UI carries on and the job finishes into the next poll.
 */
#include <stdbool.h>
#include <stdio.h>

static int failed;
#define CHECK(c) do { if (!(c)) { printf("FAIL %d %s\n", __LINE__, #c); failed++; } } while (0)

/* What the UI does with the result: 1 made, 0 still working, -1 given up on. */
static int art_result(int state /* 0 idle, 2 done */, bool ok, int waited_ms, int cap_ms)
{
    if (state == 2) return ok ? 1 : -1;
    if (waited_ms >= cap_ms && state != 0) return -1;
    return 0;
}

int main(void)
{
    CHECK(art_result(2, true, 0, 2000) == 1);    /* done: the cover */
    CHECK(art_result(2, false, 0, 2000) == -1);  /* done, none */
    CHECK(art_result(1, false, 500, 2000) == 0); /* still decoding */
    CHECK(art_result(1, false, 2000, 2000) == -1); /* the card stalled: give up */
    printf(failed ? "FAILED %d\n" : "ok\n", failed);
    return failed != 0;
}
