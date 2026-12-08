/* Pure volume mapping, no player.  Build: cc -Iapps/sloppy tests/volume_mapping_test.c */
#include <assert.h>
#include <stdio.h>
#include "sloppy_volume.h"

static void check_target(const char *name, int mn, int mx, int st, int fine)
{
    int p, v, q;
    assert(sl_vol_from_pct(0, mn, mx, st) == mn);
    assert(sl_vol_from_pct(100, mn, mx, st) == mx);
    assert(sl_vol_from_pct(-7, mn, mx, st) == mn);
    assert(sl_vol_from_pct(107, mn, mx, st) == mx);

    for (p = 1; p <= 100; p++)
        assert(sl_vol_from_pct(p, mn, mx, st) >= sl_vol_from_pct(p - 1, mn, mx, st));

    /* On the M6 and the simulator's coarse grid the first step already lands
     * at the bottom (silence in practice).  A hypothetical 0.1 dB target
     * would need a perceptual curve for that, which this port does not have;
     * the fine grid below only proves the arithmetic is invertible. */
    if (!fine)
        assert(sl_vol_from_pct(1, mn, mx, st) <= mn + 1);

    /* every reachable raw value round-trips exactly: raw -> pct -> raw */
    for (p = 0; p <= 100; p++)
    {
        v = sl_vol_from_pct(p, mn, mx, st);
        q = sl_vol_pct(v, mn, mx, st);
        assert(sl_vol_from_pct(q, mn, mx, st) == v);
        assert(q >= p);                 /* canonical position is never quieter */
    }

    /* pct -> raw -> pct is exact only where the target has 101+ steps */
    if (fine)
        for (p = 0; p <= 100; p++)
            assert(sl_vol_pct(sl_vol_from_pct(p, mn, mx, st), mn, mx, st) == p);

    /* adjacent positions never jump more than one percent of the range
     * (rounded to the target's grid) */
    for (p = 1; p <= 100; p++)
    {
        int d = sl_vol_from_pct(p, mn, mx, st) - sl_vol_from_pct(p - 1, mn, mx, st);
        assert(d >= 0 && d <= (mx - mn) / 100 + st);
    }
    printf("volume-mapping %s: ok (%d steps over %d..%d)\n", name, (mx - mn) / st + 1, mn, mx);
}

int main(void)
{
    /* the M6: whole dB, 75 steps */
    check_target("m6", -74, 0, 1, 0);
    /* the simulator's SDL codec before it follows the target: 81 steps */
    check_target("sdl", -80, 0, 1, 0);
    /* a 0.1 dB target: 741 steps, all 101 positions exact */
    check_target("fine", -740, 0, 1, 1);

    /* a range whose top is not on the step grid must not snap above it */
    assert(sl_vol_from_pct(90, 0, 6, 10) == 6);

    /* an old saved raw level keeps its attenuation: only the number moves */
    assert(sl_vol_pct(-33, -74, 0, 1) >= 50 && sl_vol_pct(-33, -74, 0, 1) <= 60);
    /* a saved limit of 50 % is the same limit the slider shows */
    assert(sl_vol_from_pct(sl_vol_pct(sl_vol_from_pct(50, -74, 0, 1), -74, 0, 1), -74, 0, 1) ==
           sl_vol_from_pct(50, -74, 0, 1));
    return 0;
}
