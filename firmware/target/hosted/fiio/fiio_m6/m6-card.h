#ifndef M6_CARD_H
#define M6_CARD_H

#include <stdbool.h>

/* Fail closed if the RAM-Linux FAT32 card is not mounted. */
bool m6_card_ready(void);

#endif
