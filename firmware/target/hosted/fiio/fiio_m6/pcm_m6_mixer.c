/* Nominal-value ALSA control writes for the M6 (see pcm_m6_mixer.h).
 *
 * Uses the same AArch32 compat layouts as pcm-m6.c: the kernel's packed
 * snd_ctl_elem_info32 is 272 bytes and snd_ctl_elem_list32 puts the four
 * counters before the pids pointer. */
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

#include "logf.h"
#include "pcm_m6_mixer.h"

#define M6_CTL_DEVICE "/dev/snd/controlC0"

struct m6_ctl_id {
    uint32_t numid, iface, device, subdevice;
    uint8_t name[44];
    uint32_t index;
};

struct m6_ctl_info {
    struct m6_ctl_id id;
    int32_t type;
    uint32_t access, count;
    int32_t owner;
    union {
        struct { int32_t min, max, step; } integer;
        struct { uint32_t items, item; char name[64]; uint32_t names_ptr, names_length; } enumerated;
        uint8_t reserved[128];
    } value;
    uint8_t reserved[64];
};

struct m6_ctl_list {
    uint32_t offset, space, used, count;   /* counters first in the compat ABI */
    struct m6_ctl_id *pids;
    uint8_t reserved[50];
};

struct m6_ctl_value {
    struct m6_ctl_id id;
    uint32_t indirect;
    union { int32_t integer[128]; uint8_t data[512]; } value;
    uint8_t reserved[128];
};

#define M6_CTL_LIST   _IOWR('U', 0x10, struct m6_ctl_list)
#define M6_CTL_INFO   _IOWR('U', 0x11, struct m6_ctl_info)
#define M6_CTL_WRITE  _IOWR('U', 0x13, struct m6_ctl_value)

#define M6_CTL_TYPE_BOOLEAN    1
#define M6_CTL_TYPE_INTEGER    2
#define M6_CTL_TYPE_ENUMERATED 3

static uint32_t find_numid(int fd, const char *name)
{
    static struct m6_ctl_id ids[128];
    struct m6_ctl_list list;

    memset(&list, 0, sizeof list);
    list.pids = ids;
    list.space = sizeof ids / sizeof ids[0];
    if (ioctl(fd, M6_CTL_LIST, &list) < 0)
        return 0;

    for (uint32_t i = 0; i < list.used && i < list.space; i++)
        if (!strcmp((const char *)ids[i].name, name))
            return ids[i].numid;
    return 0;
}

static int write_value(int fd, uint32_t numid, int32_t value)
{
    struct m6_ctl_value v;

    memset(&v, 0, sizeof v);
    v.id.numid = numid;
    v.value.integer[0] = value;
    return ioctl(fd, M6_CTL_WRITE, &v);
}

void m6_mixer_apply(const struct m6_mixer_item *items, unsigned int count)
{
    int fd = open(M6_CTL_DEVICE, O_RDWR | O_CLOEXEC);
    if (fd < 0)
    {
        logf("M6 mixer: cannot open %s: %d", M6_CTL_DEVICE, errno);
        return;
    }

    for (unsigned int i = 0; i < count; i++)
    {
        struct m6_ctl_info info;
        uint32_t numid = find_numid(fd, items[i].name);

        if (!numid)
        {
            /* The stock route file names controls this codec build lacks. */
            logf("M6 mixer: no control '%s'", items[i].name);
            continue;
        }

        memset(&info, 0, sizeof info);
        info.id.numid = numid;
        if (ioctl(fd, M6_CTL_INFO, &info) < 0)
        {
            logf("M6 mixer: info '%s' failed: %d", items[i].name, errno);
            continue;
        }

        int32_t raw;
        if (info.type == M6_CTL_TYPE_ENUMERATED)
        {
            uint32_t items_count = info.value.enumerated.items, found = items_count;
            for (uint32_t k = 0; k < items_count; k++)
            {
                struct m6_ctl_info it;

                memset(&it, 0, sizeof it);
                it.id = info.id;
                it.value.enumerated.item = k;
                if (ioctl(fd, M6_CTL_INFO, &it) == 0 &&
                    !strcmp((const char *)it.value.enumerated.name, items[i].value))
                {
                    found = k;
                    break;
                }
            }
            if (found == items_count)
            {
                logf("M6 mixer: '%s' has no item '%s'", items[i].name, items[i].value);
                continue;
            }
            raw = (int32_t)found;
        }
        else if (info.type == M6_CTL_TYPE_INTEGER || info.type == M6_CTL_TYPE_BOOLEAN)
        {
            if (!strcmp(items[i].value, "On") || !strcmp(items[i].value, "1"))
                raw = info.type == M6_CTL_TYPE_INTEGER ? info.value.integer.max : 1;
            else
                raw = 0;
        }
        else
            continue;

        if (write_value(fd, numid, raw) < 0)
            logf("M6 mixer: write '%s' failed: %d", items[i].name, errno);
    }

    close(fd);
}
