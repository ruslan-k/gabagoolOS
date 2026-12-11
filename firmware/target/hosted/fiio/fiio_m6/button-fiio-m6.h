/* Jack state for the M6. The switch driver reports 0 with nothing plugged in;
 * Rockbox fixes headphones_inserted() at build time, so this reads the switch. */
#ifndef M6_BUTTON_H
#define M6_BUTTON_H

#include <stdbool.h>

bool m6_headphones_inserted(void);

#endif
