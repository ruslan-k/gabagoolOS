/* Prints the supplicant's wpa_state for wlan0, for the root-side DHCP watcher. */
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>
int main(void) {
    const char *path = "/run/ws/wlan0";
    int fd = socket(AF_UNIX, SOCK_DGRAM, 0);
    if (fd < 0) return 1;
    struct sockaddr_un local = { .sun_family = AF_UNIX };
    if (bind(fd, (struct sockaddr *)&local, sizeof(sa_family_t)) < 0) return 1;
    struct sockaddr_un a = { .sun_family = AF_UNIX };
    snprintf(a.sun_path, sizeof a.sun_path, "%s", path);
    if (connect(fd, (struct sockaddr *)&a, sizeof a) < 0) return 1;
    if (write(fd, "STATUS", 6) != 6) return 1;
    char buf[2048];
    ssize_t n = read(fd, buf, sizeof buf - 1);
    if (n <= 0) return 1;
    buf[n] = 0;
    char *p = strstr(buf, "wpa_state=");
    if (!p) return 1;
    p += 10;
    char *e = strpbrk(p, "\r\n");
    printf("%.*s\n", e ? (int)(e - p) : (int)strlen(p), p);
    return 0;
}
