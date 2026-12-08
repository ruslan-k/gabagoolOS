#include <assert.h>
#include <stdio.h>
#include "../sloppy_apps.h"

static void defaults(uint8_t order[SL_APPS_N], bool hidden[SL_APPS_N])
{
    for (int i = 0; i < SL_APPS_N; i++) { order[i] = (uint8_t)i; hidden[i] = false; }
}

int main(void)
{
    uint8_t order[SL_APPS_N];
    bool hidden[SL_APPS_N];
    char b[512];

    /* an old file: only the order, no "-" line */
    defaults(order, hidden);
    assert(sl_apps_parse("SLA1\n3\n1\n", 9, order, hidden));
    assert(order[0] == 3 && order[1] == 1 && order[2] == 0 && order[SL_APPS_N - 1] == SL_APPS_N - 1);
    assert(!hidden[3]);

    /* a new file: order, then the hidden ids */
    defaults(order, hidden);
    assert(sl_apps_parse("SLA1\n3\n1\n-\n0\n5\n", 16, order, hidden));
    assert(order[0] == 3 && order[1] == 1 && order[2] == 0);
    assert(hidden[0] && hidden[5] && !hidden[1]);

    /* round-trip writes and reads the same state */
    assert(sl_apps_format(b, sizeof b, order, hidden) > 0);
    uint8_t order2[SL_APPS_N];
    bool hidden2[SL_APPS_N];
    assert(sl_apps_parse(b, (int)strlen(b), order2, hidden2));
    assert(memcmp(order, order2, sizeof order) == 0);
    assert(memcmp(hidden, hidden2, sizeof hidden) == 0);

    /* invalid prefix, duplicate, and out-of-range ids do not corrupt the list */
    defaults(order, hidden);
    assert(!sl_apps_parse("BAD\n0\n", 6, order, hidden));
    assert(sl_apps_parse("SLA1\n2\n2\n999\n-1\n-\n19\n", 25, order, hidden));
    assert(order[0] == 2 && order[1] == 0 && order[SL_APPS_N - 1] == SL_APPS_N - 1);
    assert(hidden[19]);

    /* a too-small buffer is refused, not truncated */
    assert(sl_apps_format(b, 8, order, hidden) < 0);

    puts("apps-test: ok (order, hidden, round-trip, malformed)");
    return 0;
}
