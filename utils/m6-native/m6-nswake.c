/*
 * Do something inside the player's mount namespace from the host.
 *
 * The player's /sys is read-only from the host side, so the backlight cannot be
 * relit by writing the host path or /proc/<pid>/root/...: enter the namespace
 * and write it there. argv: <pid> <action>, action = wake | sleep
 *
 * Build: arm-buildroot-linux-musleabihf-gcc -O2 -static -o m6-nswake m6-nswake.c
 */
#define _GNU_SOURCE
#include <stdio.h>
#include <string.h>
#include <fcntl.h>
#include <unistd.h>
#include <sched.h>

static int wr(const char *path, const char *val) {
    int fd = open(path, O_WRONLY);
    if (fd < 0) { perror(path); return -1; }
    int r = write(fd, val, strlen(val));
    close(fd);
    return r < 0 ? -1 : 0;
}

int main(int argc, char **argv) {
    if (argc < 3) { fprintf(stderr, "usage: %s <pid> wake|sleep\n", argv[0]); return 2; }
    char ns[64];
    snprintf(ns, sizeof ns, "/proc/%s/ns/mnt", argv[1]);
    int fd = open(ns, O_RDONLY);
    if (fd < 0) { perror(ns); return 1; }
    if (setns(fd, CLONE_NEWNS) < 0) { perror("setns"); return 1; }
    close(fd);

    const char *base = "/sys/devices/pwm_backlight/backlight/pwm_backlight";
    char p[128];
    if (!strcmp(argv[2], "wake")) {
        snprintf(p, sizeof p, "%s/bl_power", base);   wr(p, "0");
        snprintf(p, sizeof p, "%s/brightness", base); wr(p, "200");
        printf("woke\n");
    } else {
        snprintf(p, sizeof p, "%s/bl_power", base); wr(p, "1");
        printf("dark\n");
    }
    return 0;
}
