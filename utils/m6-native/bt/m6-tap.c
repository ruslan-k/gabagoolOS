/*
 * Tap the M6 touchscreen from the host side of the device.
 *
 * /dev/input/event1 is ft5x0x-ts. Writing an evdev record pair into the node
 * reaches the player's LVGL touch callback: mount namespaces do not stop a
 * write to the same char device. This is a test tool only.
 *
 * usage: m6-tap <event-node> <x> <y>
 * Build: arm-buildroot-linux-musleabihf-gcc -O2 -static -o m6-tap m6-tap.c
 */
#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <fcntl.h>
#include <unistd.h>
#include <time.h>
/* Kernel 3.18 on ARM32 compat: the native struct input_event is 16 bytes
 * (struct timeval is 8, not 16). <linux/input.h> from a modern toolchain gives
 * 24 and write() then returns a short count - the tap silently does nothing. */
struct m6_input_event {
    uint32_t sec;
    uint32_t usec;
    uint16_t type;
    uint16_t code;
    int32_t value;
};
#define EV_SYN 0x00
#define EV_KEY 0x01
#define EV_ABS 0x03
#define SYN_REPORT 0
#define BTN_TOUCH 0x14a
#define ABS_MT_SLOT 0x2f
#define ABS_MT_POSITION_X 0x35
#define ABS_MT_POSITION_Y 0x36
#define ABS_MT_TRACKING_ID 0x39
#define ABS_MT_PRESSURE 0x3a

static int put(int fd, unsigned type, unsigned code, int value) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    struct m6_input_event e;
    memset(&e, 0, sizeof e);
    e.sec = (uint32_t)ts.tv_sec;
    e.usec = (uint32_t)(ts.tv_nsec / 1000);
    e.type = type; e.code = code; e.value = value;
    return write(fd, &e, sizeof e) == sizeof e ? 0 : -1;
}

/* ABS_MT (protocol B) plus the BTN_TOUCH/SYN fallback: LVGL's evdev driver
 * uses whichever the device advertises, and this digitizer uses MT-B. */
static int tap(int fd, int x, int y) {
    if (put(fd, EV_ABS, ABS_MT_SLOT, 0)) return -1;
    if (put(fd, EV_ABS, ABS_MT_TRACKING_ID, 1)) return -1;
    if (put(fd, EV_ABS, ABS_MT_POSITION_X, x)) return -1;
    if (put(fd, EV_ABS, ABS_MT_POSITION_Y, y)) return -1;
    if (put(fd, EV_ABS, ABS_MT_PRESSURE, 60)) return -1;
    if (put(fd, EV_KEY, BTN_TOUCH, 1)) return -1;
    if (put(fd, EV_SYN, SYN_REPORT, 0)) return -1;
    usleep(80000);
    if (put(fd, EV_ABS, ABS_MT_TRACKING_ID, -1)) return -1;
    if (put(fd, EV_KEY, BTN_TOUCH, 0)) return -1;
    return put(fd, EV_SYN, SYN_REPORT, 0);
}

int main(int argc, char **argv) {
    if (argc < 4) { fprintf(stderr, "usage: %s <event> <x> <y>\n", argv[0]); return 2; }
    int fd = open(argv[1], O_WRONLY | O_NONBLOCK);
    if (fd < 0) { perror(argv[1]); return 1; }
    int r = tap(fd, atoi(argv[2]), atoi(argv[3]));
    close(fd);
    printf(r == 0 ? "tapped %s at %s,%s\n" : "tap failed\n", argv[1], argv[2], argv[3]);
    return r == 0 ? 0 : 1;
}
