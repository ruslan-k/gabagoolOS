#include <assert.h>
#include "../sloppy_bad_track.h"

int main(void)
{
    struct sl_bad_track_state s = {0};

    assert(!sl_bad_track_update(&s, true, "/a.mp3", 0, 0, 10000));
    assert(!sl_bad_track_update(&s, true, "/a.mp3", 2, 0, 10000));
    assert(!sl_bad_track_update(&s, true, "/a.mp3", 2, 0, 10000));
    assert(sl_bad_track_update(&s, true, "/a.mp3", 5, 0, 10000));

    /* A skip to another file resets the failure count. */
    assert(!sl_bad_track_update(&s, true, "/b.mp3", 5, 0, 10000));
    assert(!sl_bad_track_update(&s, true, "/b.mp3", 5, 100, 10000));

    /* A successful short track clears the count, not just a long one. */
    assert(!sl_bad_track_update(&s, true, "/b.mp3", 5, 1100, 2000));
    assert(!sl_bad_track_update(&s, true, "/b.mp3", 8, 1100, 2000));
    /* Stop is not a decoder failure, and the next play starts clean. */
    assert(!sl_bad_track_update(&s, false, "/b.mp3", 9, 0, 10000));
    assert(!sl_bad_track_update(&s, true, "/b.mp3", 9, 0, 10000));

    /* Error counters can restart at zero when the queue is replaced. */
    assert(!sl_bad_track_update(&s, true, "/c.mp3", 0, 0, 10000));
    assert(!sl_bad_track_update(&s, true, "/c.mp3", 2, 0, 10000));

    return 0;
}
