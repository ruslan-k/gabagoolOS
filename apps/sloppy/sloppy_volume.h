/* Volume percentage <-> the player's raw setting, without the player.
 *
 * The raw unit is whatever AUDIOHW_SETTING(VOLUME) declares: on the M6 it is
 * whole dB (-74..0), on other targets 0.1 dB.  The slider has 101 positions,
 * so on a 75-step attenuator some neighbouring positions share a level; that
 * is physics, not rounding.  What this mapping guarantees:
 *   - 0 % is the bottom (the M6 turns it into a real mute);
 *   - 100 % is the same ceiling the target always had;
 *   - the curve is monotonic and never jumps by more than one percent of the
 *     range between neighbouring percentages;
 *   - every reachable raw value round-trips exactly (raw -> pct -> raw), and
 *     pct -> raw -> pct never changes the raw level; when two positions share
 *     a level the displayed position rounds up to the next one.
 * Where the target has at least 101 steps (the host test's fine grid), the
 * last property becomes exact identity for all 101 positions.
 */
#ifndef SLOPPY_VOLUME_H
#define SLOPPY_VOLUME_H

static int sl_vol_snap(int v, int mn, int mx, int st)
{
    int s;
    if (v <= mn) return mn;
    if (v >= mx) return mx;
    if (st < 1) st = 1;
    s = mn + (v - mn + st / 2) / st * st;
    return s > mx ? mx : s;
}

static int sl_vol_from_pct(int pct, int mn, int mx, int st)
{
    if (mx <= mn) return mn;
    if (pct <= 0) return mn;
    if (pct >= 100) return mx;
    return sl_vol_snap(mn + ((mx - mn) * pct + 50) / 100, mn, mx, st);
}

/* Canonical reading: the largest position that is not above the level.  Two
 * positions sharing a level read back as the upper one; the raw value they
 * both map to is unchanged, so no jump in loudness, only in the number. */
static int sl_vol_pct(int v, int mn, int mx, int st)
{
    int lo = 1, hi = 100;
    if (mx <= mn || v <= mn) return 0;
    while (lo < hi)
    {
        int mid = (lo + hi + 1) / 2;
        if (sl_vol_from_pct(mid, mn, mx, st) <= v) lo = mid;
        else hi = mid - 1;
    }
    return lo;
}

#endif
