#include <sys/socket.h>
#include <sys/un.h>
#include <poll.h>
#include <stddef.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/types.h>
#include <errno.h>
static int wpa_talk(const char *cmd, char *out, size_t cap)
{
    static const char *const socks[] = { "/run/ws/wlan0", "/run/wpa_supplicant/wlan0",
                                         "/data/misc/wifi/sockets/wlan0", NULL };
    if (cap < 2) return -1;
    out[0] = '\0';
    int fd = -1;
    for (int i = 0; socks[i] && fd < 0; i++)
    {
        if (access(socks[i], F_OK)) continue;
        int s = socket(AF_UNIX, SOCK_DGRAM | SOCK_CLOEXEC | SOCK_NONBLOCK, 0);
        if (s < 0) return -1;
        /* wpa_supplicant replies to the sender's address; an unbound client hangs in recv. */
        struct sockaddr_un local = { .sun_family = AF_UNIX };
        if (bind(s, (struct sockaddr *)&local, sizeof(sa_family_t)) < 0) { close(s); return -1; }
        struct sockaddr_un a;
        memset(&a, 0, sizeof a);
        a.sun_family = AF_UNIX;
        snprintf(a.sun_path, sizeof a.sun_path, "%s", socks[i]);
        if (!connect(s, (struct sockaddr *)&a, sizeof a)) fd = s; else close(s);
    }
    if (fd < 0) return -1;
    if (send(fd, cmd, strlen(cmd), 0) < 0) { close(fd); return -1; }
    struct pollfd p = { .fd = fd, .events = POLLIN };
    if (poll(&p, 1, 500) <= 0 || !(p.revents & POLLIN)) { close(fd); return -1; }
    ssize_t n = recv(fd, out, cap - 1, 0);
    close(fd);
    if (n < 0) return -1;
    out[n] = '\0';
    if (n > 3 && out[0] >= '0' && out[0] <= '9' && out[3] == ' ') memmove(out, out + 4, (size_t)n - 3);
    return 0;
}


static void wipe_buf(void *p, size_t n)
{
    volatile unsigned char *v = (volatile unsigned char *)p;
    while (n--) *v++ = 0;
}

int main(int argc, char **argv) {
    /* Accepts either argv[1] or "-" (read single command from stdin so
     * credentials such as PSK never appear in /proc/PID/cmdline).
     * Only the first verb token is upper-cased so SSIDs and PSKs keep case. */
    if (argc < 2) return 2;
    char cmd[1024];
    if (!strcmp(argv[1], "-")) {
        if (!fgets(cmd, sizeof cmd, stdin)) return 2;
        size_t len = strlen(cmd);
        while (len > 0 && (cmd[len - 1] == '\n' || cmd[len - 1] == '\r')) cmd[--len] = '\0';
        if (len == 0) return 2;
    } else {
        if (strlen(argv[1]) >= sizeof cmd) return 2;
        strcpy(cmd, argv[1]);
    }
    if (strchr(cmd, '\n') || strchr(cmd, '\r')) { wipe_buf(cmd, sizeof cmd); return 2; }

    /* Upper-case ONLY the leading verb token up to the first space. */
    char *sp = cmd;
    while (*sp && *sp != ' ') {
        if (*sp >= 'a' && *sp <= 'z') *sp = (char)(*sp - 'a' + 'A');
        sp++;
    }
    size_t verb_len = (size_t)(sp - cmd);

    /* Android's supplicant socket is wifi:wifi 0770; native /run/ws is root-owned. */
    if (getuid() == 0 && access("/run/ws/wlan0", F_OK) != 0 &&
        access("/run/wpa_supplicant/wlan0", F_OK) != 0 &&
        access("/data/misc/wifi/sockets/wlan0", F_OK) == 0) {
        if (setgid(1010) < 0) { wipe_buf(cmd, sizeof cmd); return 3; }
        if (setuid(1010) < 0) { wipe_buf(cmd, sizeof cmd); return 3; }
    }
    alarm(3);
    char out[8192];
    int rc = wpa_talk(cmd, out, sizeof out);
    alarm(0);
    /* Log only the verb, never arguments (SSID/PSK). */
    printf("CMD=%.*s RC=%d LEN=%zu\n", (int)verb_len, cmd, rc, rc ? 0 : strlen(out));
    if (!rc) printf("%s\n", out);
    wipe_buf(cmd, sizeof cmd);
    return rc ? 1 : 0;
}
