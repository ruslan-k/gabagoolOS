/* Full Classic bring-up on the H4 node, in the order the stock tool proves works:
 * one open, identity commands, scan enable, then a long inquiry that fans out to
 * an HCI log so a host stack can replay it. */
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include <termios.h>

static int64_t now_ms(void) {
    struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t);
    return (int64_t)t.tv_sec * 1000 + t.tv_nsec / 1000000;
}
static int read_event(int fd, unsigned char *buf, int64_t deadline) {
    size_t used = 0, needed = 3;
    while (used < needed) {
        int64_t rem = deadline - now_ms();
        if (rem <= 0) return 6;
        struct pollfd p = { .fd = fd, .events = POLLIN };
        int r = poll(&p, 1, (int)rem);
        if (r < 0) { if (errno == EINTR) continue; return 3; }
        if (r == 0) return 6;
        ssize_t n = read(fd, buf + used, needed - used);
        if (n <= 0) return 3;
        used += (size_t)n;
        if (used >= 3) { if (buf[0] != 4) return 4; needed = 3u + buf[2]; }
    }
    return 0;
}
static int cmd(int fd, const char *label, uint16_t opcode, const unsigned char *par, unsigned plen) {
    unsigned char frame[260] = { 1, opcode & 255, opcode >> 8, (unsigned char)plen };
    memcpy(frame + 4, par, plen);
    if (write(fd, frame, 4u + plen) != (ssize_t)(4u + plen)) { perror(label); return 3; }
    unsigned char b[258];
    int64_t deadline = now_ms() + 3000;
    for (;;) {
        int rc = read_event(fd, b, deadline);
        if (rc == 6) { fprintf(stderr, "%s: no reply\n", label); return 6; }
        if (rc) { fprintf(stderr, "%s: rc=%d\n", label, rc); return rc; }
        if (b[1] == 0x0e && b[2] >= 4 && (uint16_t)(b[4] | (uint16_t)b[5] << 8) == opcode) {
            printf("%-12s status=%u\n", label, b[6]);
            return b[6] ? 5 : 0;
        }
        if (b[1] == 0x0f) continue;
    }
}
int main(int argc, char **argv) {
    const char *dev = argc > 1 ? argv[1] : "/dev/scsc_h4_0";
    int secs = argc > 2 ? atoi(argv[2]) : 20;
    int fd = open(dev, O_RDWR | O_NOCTTY);
    if (fd < 0) { perror(dev); return 2; }

    /* Without this the node answers nothing: as a plain file it returns one
     * stale event forever. Raw termios is what makes the H4 channel live. */
    struct termios t;
    if (tcgetattr(fd, &t) == 0) {
        cfmakeraw(&t);
        t.c_cflag |= CLOCAL | CREAD;
        tcsetattr(fd, TCSANOW, &t);
        printf("raw tty set\n");
    } else {
        perror("tcgetattr"); return 2;
    }

    unsigned char none[1] = {0};
    unsigned char emask[8] = {0xff,0x9f,0xff,0xbf,0x07,0xf8,0xbf,0x3d};
    unsigned char scan_en[1] = {3};
    int rc = 0;
    if ((rc = cmd(fd, "version",  0x1001, none, 0))) return rc;
    if ((rc = cmd(fd, "bd_addr",  0x1009, none, 0))) return rc;
    if ((rc = cmd(fd, "bufsize",  0x1005, none, 0))) return rc;
    if ((rc = cmd(fd, "features", 0x1003, none, 0))) return rc;
    if ((rc = cmd(fd, "evt_mask", 0x0c01, emask, 8))) return rc;
    if ((rc = cmd(fd, "scan_en",  0x0c1a, scan_en, 1))) return rc;

    /* Inquiry is opcode 0x0401: low byte 0x01, high byte 0x04. The long write
     * used to send 01 01, so the controller saw opcode 0x0101 and answered
     * "Command Disallowed" (0x04). */
    unsigned char inq[5] = {0x33, 0x8b, 0x9e, (unsigned char)secs, 0};
    unsigned char pkt[9] = {1, 0x01, 0x04, 5, inq[0], inq[1], inq[2], inq[3], inq[4]};
    if (write(fd, pkt, sizeof pkt) != (ssize_t)sizeof pkt) perror("inq");

    int64_t deadline = now_ms() + (int64_t)secs * 1280 + 8000;
    unsigned char b[258]; int peers = 0, accepted = 0;
    for (;;) {
        int r = read_event(fd, b, deadline);
        if (r == 6) { printf("timeout\n"); break; }
        if (r) { fprintf(stderr, "read rc=%d\n", r); break; }
        if (b[1] == 0x0f && b[2] >= 4) {
            uint16_t op = (uint16_t)(b[4] | b[5] << 8);
            printf("cmd_status 0x%04x -> %u\n", op, b[6]);
            if (op == 0x0401) { if (b[6]) { printf("inquiry REJECTED\n"); break; } accepted = 1; printf("inquiry accepted\n"); }
        } else if (b[1] == 2) {
            for (unsigned i = 0; i < b[3]; i++) {
                const unsigned char *a = b + 4 + 14u * i;
                printf("peer %02X:%02X:%02X:%02X:%02X:%02X class=%02x%02x%02x\n",
                       a[5],a[4],a[3],a[2],a[1],a[0], a[8],a[7],a[6]);
                fflush(stdout);
                peers++;
            }
        } else if (b[1] == 1) {
            printf("inquiry_complete accepted=%d status=%u peers=%d\n", accepted, b[3], peers);
            break;
        }
    }
    close(fd);
    return 0;
}
