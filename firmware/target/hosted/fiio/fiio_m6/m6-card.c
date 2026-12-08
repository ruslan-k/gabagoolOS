#include <linux/magic.h>
#include <sys/vfs.h>
#include <string.h>
#include "config.h"
#include "m6-card.h"

bool m6_card_ready(void)
{
    struct statfs fs;
    return statfs(PIVOT_ROOT, &fs) == 0 && fs.f_type == MSDOS_SUPER_MAGIC;
}

/* M6 has no HiBy NOS DAC and no BT transport yet; keep upstream sloppy linked. */
bool hiby_dac_has_nos(void) { return false; }
void hiby_dac_set_nos(bool on) { (void)on; }
void hiby_bt_last_why(char *out, int size) { if (size > 0) out[0] = '\0'; }
void sl_bt_last_why(char *out, int size) { if (size > 0) out[0] = '\0'; }
