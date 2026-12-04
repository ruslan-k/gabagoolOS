/* gcc -Wall -Wextra -I.. card_test.c ../m6-card.c -Wl,--wrap=statfs -o card_test */
#include <assert.h>
#include <errno.h>
#include <linux/magic.h>
#include <string.h>
#include <sys/vfs.h>
#include "config.h"
#include "m6-card.h"

static int ret;
static long type;
int __wrap_statfs(const char *path, struct statfs *fs)
{
    assert(strcmp(path, PIVOT_ROOT) == 0);
    if (ret) { errno = ENOENT; return -1; }
    fs->f_type = type;
    return 0;
}

int main(void)
{
    ret = 1; assert(!m6_card_ready());
    ret = 0; type = EXT4_SUPER_MAGIC; assert(!m6_card_ready());
    type = MSDOS_SUPER_MAGIC; assert(m6_card_ready());
    return 0;
}
