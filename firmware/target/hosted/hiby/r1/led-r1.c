/***************************************************************************
 *             __________               __   ___
 *   Open      \______   \ ____   ____ |  | _\_ |__   _______  ___
 *   Source     |       _//  _ \_/ ___\|  |/ /| __ \ /  _ \  \/  /
 *   Jukebox    |    |   (  <_> )  \___|    < | \_\ (  <_> > <  <
 *   Firmware   |____|_  /\____/ \___  >__|_ \|___  /\____/__/\_ \
 *                     \/            \/     \/    \/            \/
 *
 * Copyright (C) 2025 Melissa Autumn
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
#include <sys/types.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <stdbool.h>
#include <unistd.h>
#include <string.h>
#include <stdio.h>
#include <pthread.h>
#include "config.h"
#include "backlight-target.h"
#include "sysfs.h"
#include "panic.h"
#include "lcd.h"
#include "settings.h"

static const char * const sysfs_blue_led =
"/sys/class/leds/blue/brightness";
static const char * const sysfs_red_led =
"/sys/class/leds/red/brightness";
static const char * const sysfs_red_trigger =
"/sys/class/leds/red/trigger";

/* Ref: https://guide.hiby.com/en/docs/products/audio_player/hiby_r1/guide#led-indicator

Note: The red breathing effect seems to be just the "breathing" led trigger.
By default red is turned off and blue is set to 50 brightness.
*/
enum R1_LEDS {
    LED_INVALID = -1,
    LED_OFF = 0,
    LED_BLUE,
    LED_RED,
};

#define DEFAULT_BRIGHTNESS 50

int _last_brightness = DEFAULT_BRIGHTNESS;
int _last_led = LED_INVALID;

void _set_led(enum R1_LEDS led) {
    if (_last_led != led) {
        _last_led = led;

        if (_last_brightness == 0) {
            _last_brightness = DEFAULT_BRIGHTNESS;
        }

        switch(led) {
        case LED_OFF:
            sysfs_set_int(sysfs_blue_led, 0);
            sysfs_set_int(sysfs_red_led, 0);
            break;
        case LED_BLUE:
            sysfs_set_int(sysfs_blue_led, _last_brightness);
            sysfs_set_int(sysfs_red_led, 0);
            break;
        case LED_RED:
            sysfs_set_int(sysfs_blue_led, 0);
            sysfs_set_int(sysfs_red_led, _last_brightness);
            sysfs_set_string(sysfs_red_trigger, "breathing");
            break;
        default:
            break;
        }
    }
}

#ifdef HAVE_GENERAL_PURPOSE_LED
void led_hw_brightness(int brightness)
{
    if (brightness != _last_brightness) {
        _last_brightness = brightness;
        _set_led(_last_led);
    }
}

/* GabagoolOS: the light while a cable is in. Nothing ever called
 * led_hw_charging() or led_hw_charged(), so an R1 on a charger showed no
 * light at all. The player says when a cable is in (led_hw_power, every
 * couple of seconds); the power chip says whether the battery is taking
 * charge. Red breathing while it charges, blue when it is full or held at
 * the charge limit, and with no cable the LED indicator setting as before. */
static const char * const sysfs_charge_status =
"/sys/class/power_supply/axp_battery/status";

static int _want = LED_OFF;              /* the LED indicator's own state */
static int _power = LED_OFF;             /* a cable's: LED_RED, LED_BLUE or none */

/* The USB thread, the backlight's callers and the interface all come here.
 * Two at once left the light off with a cable in: one was half way through
 * writing "off" when the other wrote "blue", and the late half won. One at
 * a time, and each writes what both want as it is then. Nothing in here
 * waits on the Rockbox kernel, so holding the lock cannot stall a thread. */
static pthread_mutex_t _led_lock = PTHREAD_MUTEX_INITIALIZER;

static void _apply_checked(bool look)
{
    int led, blue = 1;
    pthread_mutex_lock(&_led_lock);
    led = _power != LED_OFF ? _power : _want;
    /* asked for blue and remembered as blue, but dark: written again */
    if (look && led == LED_BLUE && _last_led == LED_BLUE &&
        sysfs_get_int(sysfs_blue_led, &blue) && blue == 0)
        _last_led = LED_INVALID;
    _set_led(led);
    pthread_mutex_unlock(&_led_lock);
}

static void _apply(void)
{
    _apply_checked(false);
}

void led_hw_power(bool cable)
{
    char status[16] = "";
    int power = LED_OFF;
    if (cable)
    {
        sysfs_get_string(sysfs_charge_status, status, sizeof(status));
        power = strncmp(status, "Charging", 8) ? LED_BLUE : LED_RED;
    }
    _power = power;                      /* never "off" in between: see the lock */
    _apply_checked(true);
}

void led_hw_on(void)
{
    _want = global_settings.use_led_indicators ? LED_BLUE : LED_OFF;
    _apply();
}

void led_hw_off(void)
{
    _want = LED_OFF;
    _apply();
}

void led_hw_charging(void)
{
    _power = LED_RED;
    _apply();
}

void led_hw_charged(void)
{
    _power = LED_BLUE;
    _apply();
}

void led_hw_set_mode(bool mode)
{
    if (mode) {
        led_hw_on();
    }
    else {
        led_hw_off();
    }
}
#endif

