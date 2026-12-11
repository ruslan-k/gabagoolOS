/* Cold-boot test with full instrumentation, per the consult: dump every raw
 * byte, verify the exact TX frame, and check whether ANY Command Status comes
 * back. Distinguishes a host bug from a firmware fault. */
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

static int64_t now_ms(void)
{
    struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t);
    return (int64_t)t.tv_sec * 1000 + t.tv_nsec / 1000000;
}

static void hexdump(const char *tag, const unsigned char *b, int n)
{
    printf("%s (%d):", tag, n);
    for (int i = 0; i < n; i++) printf(" %02x", b[i]);
    printf("\n");
}

/* Read one complete H4 event, dumping raw bytes as they arrive. */
static int read_ev(int fd, unsigned char *buf, int cap, int64_t deadline, int noisy)
{
    int used = 0, need = 3;
    while (used < need) {
        int64_t rem = deadline - now_ms();
        if (rem <= 0) return 6;
        struct pollfd p = { .fd = fd, .events = POLLIN };
        int r = poll(&p, 1, (int)rem);
        if (r < 0) { if (errno == EINTR) continue; return 3; }
        if (r == 0) return 6;
        ssize_t n = read(fd, buf + used, need - used);
        if (n <= 0) return 3;
        if (noisy) hexdump("  raw rx", buf + used, (int)n);
        used += (int)n;
        if (used >= 3 && buf[0] != 0x04) return 4;
        if (used >= 3) need = 3 + buf[2];
        if (need > cap) return 4;
    }
    return 0;
}

static int tx(int fd, const char *label, uint16_t op, const unsigned char *par, unsigned plen)
{
    unsigned char f[300] = { 1, (unsigned char)(op & 255), (unsigned char)(op >> 8), (unsigned char)plen };
    if (plen) memcpy(f + 4, par, plen);
    ssize_t w = write(fd, f, 4 + plen);
    printf("TX %-13s op=0x%04x len=%u write=%zd %s\n", label, op, 4 + plen, w,
           w == (ssize_t)(4 + plen) ? "OK" : strerror(errno));
    if (w <= 0) return (int)w;
    hexdump("  frame", f, (int)(4 + plen));
    return 0;
}

int main(int argc, char **argv)
{
    int cold = (argc > 1 && strcmp(argv[1], "cold") == 0);
    printf("=== %s run, uptime ", cold ? "COLD" : "WARM");
    { FILE *u = fopen("/proc/uptime", "r"); double d = 0; if (u) { fscanf(u, "%lf", &d); fclose(u); } printf("%.0f s ===\n", d); }

    int fd = open("/dev/scsc_h4_0", O_RDWR | O_NOCTTY | O_NONBLOCK);
    if (fd < 0) { perror("open"); return 2; }
    printf("open OK fd=%d\n", fd);

    unsigned char b[600], none[1] = {0};
    int64_t dl;

    tx(fd, "reset", 0x0c03, none, 0);
    dl = now_ms() + 3000;
    for (;;) {
        int rc = read_ev(fd, b, sizeof b, dl, 1);
        if (rc == 6) { printf("  reset: NO REPLY\n"); break; }
        if (rc) { printf("  reset: rc=%d\n", rc); break; }
        printf("  ev code=0x%02x plen=%u\n", b[1], b[2]);
        if (b[1] == 0x0e && (uint16_t)(b[4] | b[5] << 8) == 0x0c03) { printf("  reset status=%u\n", b[6]); break; }
        if (b[1] == 0x0f && (uint16_t)(b[4] | b[5] << 8) == 0x0c03) { printf("  reset(cmd status)=%u\n", b[6]); }
    }

    /* Inquiry: known-good path, to prove the transport still works now. */
    unsigned char inq[5] = { 0x33, 0x8b, 0x9e, 8, 0 };
    tx(fd, "inquiry", 0x0401, inq, 5);
    dl = now_ms() + 14000;
    int peers = 0;
    for (;;) {
        int rc = read_ev(fd, b, sizeof b, dl, 1);
        if (rc == 6) { printf("  inquiry: timeout after %d peer(s)\n", peers); break; }
        if (rc) { printf("  inquiry rc=%d\n", rc); break; }
        printf("  ev code=0x%02x plen=%u\n", b[1], b[2]);
        if (b[1] == 0x02 && b[2] >= 12) {
            printf("  PEER %02X:%02X:%02X:%02X:%02X:%02X\n",
                   b[9], b[8], b[7], b[6], b[5], b[4]);
            peers++;
        }
        if (b[1] == 0x01) { printf("  inquiry complete, peers=%d\n", peers); break; }
    }

    /* Create_Connection, spec-exact: 13 param bytes, BD_ADDR LSB first. */
    unsigned char cc[13];
    memset(cc, 0, sizeof cc);
    unsigned m[6];
    if (sscanf(argc > 2 ? argv[2] : "50:5E:5C:2D:4C:02",
               "%x:%x:%x:%x:%x:%x", &m[0],&m[1],&m[2],&m[3],&m[4],&m[5]) != 6) {
        printf("bad addr\n"); return 2;
    }
    for (int i = 0; i < 6; i++) cc[i] = (unsigned char)m[5 - i];
    cc[6] = 0x18;  /* DM1|DH1|DM3|DH3 */
    cc[7] = 0x00;  /* Packet_Type is 11 bits, so it spans cc[6..7] */
    cc[8] = 0x00;  /* page scan repetition R0 */
    cc[9] = 0x00;  /* reserved */
    cc[10] = 0x00; cc[11] = 0x00;  /* clock offset */
    cc[12] = 0x01; /* allow role switch -- cc[11] is Clock_Offset MSB, not this */
    tx(fd, "create_conn", 0x0405, cc, 13);

    dl = now_ms() + 20000;
    int saw_status = 0;
    for (;;) {
        int rc = read_ev(fd, b, sizeof b, dl, 1);
        if (rc == 6) { printf("  create_conn: timeout, saw_command_status=%d\n", saw_status); break; }
        if (rc) { printf("  create_conn rc=%d\n", rc); break; }
        printf("  ev code=0x%02x plen=%u\n", b[1], b[2]);
        if (b[1] == 0x0f) { saw_status = 1; printf("  COMMAND STATUS op=0x%04x st=%u\n",
                                                   (unsigned)(b[4] | b[5] << 8), b[6]); }
        if (b[1] == 0x03) { printf("  CONNECTION COMPLETE status=%u handle=0x%04x\n",
                                   b[3], (unsigned)(b[4] | b[5] << 8)); break; }
    }
    close(fd);
    return 0;
}
