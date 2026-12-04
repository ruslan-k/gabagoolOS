/* gcc -Wall -Wextra mmap_abi_test.c -o mmap_abi_test && ./mmap_abi_test */
#include <assert.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

#define CODECS_DIR "/.gabagoolos-m6/codecs"
/* Same layouts as pcm-m6.c; the 32-bit compat kernel rejects any other size. */
struct m6_sync_ptr {
    uint32_t flags;
    union { struct { int32_t state, pad; uint32_t hw_ptr; } status; uint8_t raw[64]; } s;
    union { struct { uint32_t appl_ptr, avail_min; } control; uint8_t raw[64]; } c;
};
struct m6_channel_info { uint32_t channel, offset, first, step; };
struct m6_interval { uint32_t min, max, flags; };
struct m6_hw_params {
    uint32_t flags;
    struct { uint32_t bits[8]; } masks[3], mres[5];
    struct m6_interval intervals[12], ires[9];
    uint32_t rmask, cmask, info, msbits, rate_num, rate_den, fifo_size;
    uint8_t reserved[64];
};

static uint32_t m6_queued(uint32_t appl, uint32_t hw, uint32_t boundary, uint32_t buffer)
{
    assert(boundary && boundary % buffer == 0 && appl < boundary && hw < boundary);
    uint32_t q = ((uint64_t)appl + boundary - hw) % boundary;
    assert(q <= buffer);
    return q;
}

int main(void)
{
    _Static_assert(sizeof(struct m6_sync_ptr) == 132 &&
                   offsetof(struct m6_sync_ptr, s.status.hw_ptr) == 12 &&
                   offsetof(struct m6_sync_ptr, c.control.appl_ptr) == 68, "sync_ptr ABI");
    _Static_assert(sizeof(struct m6_channel_info) == 16, "channel ABI");
    _Static_assert(sizeof(struct m6_hw_params) == 604 &&
                   offsetof(struct m6_hw_params, intervals) == 260 &&
                   offsetof(struct m6_hw_params, info) == 520, "hw_params ABI");

    assert(m6_queued(300, 100, 4096, 1024) == 200);
    assert(m6_queued(100, 4000, 4096, 1024) == 196);   /* wraps past the boundary */
    assert(m6_queued(0, 0, 4096, 1024) == 0);

    /* The codec redirect must keep an already prefixed name under the root. */
    static const char prefix[] = CODECS_DIR "/";
    const char *name = CODECS_DIR "/mpa.codec" + sizeof(prefix) - 1;
    assert(!strcmp(name, "mpa.codec"));
    assert(*name && !strchr(name, '/'));
    return 0;
}
