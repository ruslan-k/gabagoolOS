#include <linux/magic.h>
#include <sys/vfs.h>
#include "config.h"
#include "m6-card.h"

bool m6_card_ready(void)
{
    struct statfs fs;
    return statfs(PIVOT_ROOT, &fs) == 0 && fs.f_type == MSDOS_SUPER_MAGIC;
}
