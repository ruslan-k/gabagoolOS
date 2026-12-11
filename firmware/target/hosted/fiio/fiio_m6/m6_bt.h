/***************************************************************************
 *             __________               __   ___.
 *   Open      \______   \ ____   ____ |  | _\_ |__   _______  ___
 *   Source     |       _//  _ \_/ ___\|  |/ /| __ \ /  _ \  \/  /
 *   Jukebox    |    |   (  <_> )  \___|    < | \_\ (  <_> > <  <
 *   Firmware   |____|_  /\____/ \___  >__|_ \|___  /\____/__/\_ \
 *                     \/            \/     \/    \/            \/
 *
 * Copyright (C) 2026 by GabagoolOS contributors
 *
 * This program is free software; you can redistribute it and/or
 * modify it under the terms of the GNU General Public License
 * as published by the Free Software Foundation; either version 2
 * of the License, or (at your option) any later version.
 *
 * This software is distributed on an "AS IS" basis, WITHOUT WARRANTY OF ANY
 * KIND, either express or implied.
 *
 ****************************************************************************/
/* Supervises the Bluetooth audio stack on the FiiO M6.
 *
 * The A2DP source is a separate process (BlueKitchen BTstack, posix-h4 port)
 * because its licence cannot be linked into GPLv2 firmware. This file is the
 * thing that starts, watches and stops it, so the player can offer Bluetooth
 * audio as a feature instead of a shell script.
 *
 * Design rules, each learned the hard way on this device:
 *
 *  - One owner of the HCI node. /dev/scsc_h4_0 is exclusive, so a second stack
 *    gets EBUSY and the radio is unusable until the first one dies.
 *  - The node does not survive a boot: the Linux root's /dev is an empty tmpfs
 *    and the SCSC character device has to be made every session (c 246 0).
 *  - The child must die with us. If the player is killed and the stack is not,
 *    the next session cannot open the radio.
 *  - State is published in a file, not shared memory: the UI thread polls it
 *    and there is no window for a torn read.
 */
#ifndef M6_BT_H
#define M6_BT_H

#include <stdbool.h>

enum m6_bt_state
{
    M6_BT_OFF = 0,      /* nothing running */
    M6_BT_STARTING,     /* child spawned, waiting for the radio */
    M6_BT_IDLE,         /* radio up, nobody connected */
    M6_BT_CONNECTING,
    M6_BT_STREAMING,    /* audio is being sent */
    M6_BT_FAILED        /* child exited or the radio refused */
};

/* Bring the stack up. Returns false when it cannot even be started; the
 * detailed reason is in the state file. */
bool m6_bt_start(void);

/* Ask the stack to stop and reap it. Safe to call when it is not running. */
void m6_bt_stop(void);

/* Current state, read without blocking. */
enum m6_bt_state m6_bt_get(void);

/* One line for the UI: "Streaming", "Pairing…", "Radio did not start", or
 * empty when it is off. Never NULL. */
const char *m6_bt_text(void);

/* Called from the UI tick: reaps a child that died on its own, so a crashed
 * stack does not look alive forever. */
void m6_bt_poll(void);

#endif /* M6_BT_H */
