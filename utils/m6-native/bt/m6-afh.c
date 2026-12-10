/*
 * Tell the BT controller that Wi-Fi owns 2415-2439 MHz (channels 13..37).
 *
 * The M6 sits on Wi-Fi channel 4 (2427 MHz) and A2DP starves it; AFH is the
 * controller's own avoidance mechanism, and its host classification lets us
 * name the polluted slice. BR/EDR needs >= 20 usable channels, so we mark
 * exactly 25 as bad and leave the rest "unknown" for the controller to judge.
 *
 * Build (device toolchain):
 *   arm-buildroot-linux-musleabihf-gcc -O2 -static -o m6-afh m6-afh.c
 * Run:  m6-afh /dev/scsc_h4_0
 */
#include <stdio.h>
#include <string.h>
#include <fcntl.h>
#include <unistd.h>
#include <poll.h>
#include <stdint.h>

static int xfer(int fd, const uint8_t *cmd, int len, uint8_t *ev, int evlen) {
    if (write(fd, cmd, len) != len) { perror("write"); return -1; }
    struct pollfd p = { .fd = fd, .events = POLLIN };
    if (poll(&p, 1, 3000) <= 0) { fprintf(stderr, "timeout\n"); return -1; }
    int n = read(fd, ev, evlen);
    if (n < 7) { fprintf(stderr, "short read %d\n", n); return -1; }
    return n;
}

/* Command Complete: 04 0E len ncmd opcode_lo opcode_hi status */
static int status_of(const uint8_t *ev, int n) {
    for (int i = 0; i + 6 < n; i++)
        if (ev[i] == 0x04 && ev[i+1] == 0x0E)
            return ev[i+6];
    return -1;
}

int main(int argc, char **argv) {
    const char *dev = argc > 1 ? argv[1] : "/dev/scsc_h4_0";
    int fd = open(dev, O_RDWR | O_NOCTTY);
    if (fd < 0) { perror(dev); return 1; }

    uint8_t ev[256];

    /* Reset first: a fresh session, otherwise the service keeps old state. */
    uint8_t reset[] = { 0x01, 0x03, 0x0C, 0x00 };
    if (xfer(fd, reset, sizeof reset, ev, sizeof ev) < 0) return 1;
    printf("Reset status=%d\n", status_of(ev, (int)sizeof ev));

    /* Set_AFH_Host_Channel_Classification, 0x0C3F: 10 bytes = 79 bits.
     * Bit i set = channel i is bad. Channels 13..37 -> byte 1 bits 5..7,
     * bytes 2..4 bits 0..7, byte 4 bit 5. */
    uint8_t cmd[14] = { 0x01, 0x3F, 0x0C, 10,
        0x00, 0xE0, 0xFF, 0xFF, 0x3F, 0x00, 0x00, 0x00, 0x00, 0x00 };
    if (xfer(fd, cmd, sizeof cmd, ev, sizeof ev) < 0) return 1;
    int st = status_of(ev, (int)sizeof ev);
    printf("Set_AFH_Host_Channel_Classification status=%d (%s)\n",
           st, st == 0 ? "accepted" : "refused");

    /* Set_AFH_Channel_Assessment_Mode 0x0C49, param 0 = controller decides. */
    uint8_t mode[] = { 0x01, 0x49, 0x0C, 0x01, 0x00 };
    if (xfer(fd, mode, sizeof mode, ev, sizeof ev) < 0) return 1;
    printf("Set_AFH_Channel_Assessment_Mode status=%d\n", status_of(ev, (int)sizeof ev));

    close(fd);
    return st == 0 ? 0 : 2;
}
