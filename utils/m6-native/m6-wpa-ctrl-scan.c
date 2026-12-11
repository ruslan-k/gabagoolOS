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


int main(int argc, char **argv) {
    /* Any command the supplicant knows may be sent, for diagnosis; the first token
     * is upper-cased, as wpa_supplicant only accepts upper-case verbs. */
    if (argc < 2) return 2;
    if (strchr(argv[1], '\n')) return 2;
    /* wpa_supplicant accepts upper-case verbs only; the broker and the player
     * both spell ops in lower case (that is how wpa_cli callers write them). */
    {
        char *sp = argv[1];
        while (*sp) { if (*sp >= 'a' && *sp <= 'z') *sp = (char)(*sp - 'a' + 'A'); sp++; }
    }
    /* Android's supplicant socket is wifi:wifi 0770: connect only as that uid. */
    if (getuid() == 0) { setgid(1010); if (setuid(1010) < 0) return 3; }
    alarm(3);
    char out[8192];
    int rc = wpa_talk(argv[1], out, sizeof out);
    alarm(0);
    printf("CMD=%s RC=%d LEN=%zu\n", argv[1], rc, rc ? 0 : strlen(out));
    if (!rc) printf("%s\n", out);
    return rc ? 1 : 0;
}
