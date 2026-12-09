/* h4-bridge: expose the SCSC H4 UART to the host over TCP.
 *
 * The device has no nc and no socat, and the H4 node is a read-write char
 * device. One TCP client at a time; poll() both ways; a client disconnect
 * closes the serial side so the controller sees a clean HCI reset.
 */
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <poll.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

int main(int argc, char **argv)
{
    const char *dev = argc > 1 ? argv[1] : "/dev/scsc_h4_0";
    int port = argc > 2 ? atoi(argv[2]) : 9001;
    int srv = socket(AF_INET, SOCK_STREAM, 0);
    int one = 1;
    setsockopt(srv, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one);
    struct sockaddr_in a = {0};
    a.sin_family = AF_INET;
    a.sin_addr.s_addr = htonl(INADDR_ANY);
    a.sin_port = htons(port);
    if (bind(srv, (struct sockaddr *)&a, sizeof a) || listen(srv, 1)) {
        perror("bind/listen");
        return 1;
    }
    for (;;) {
        int c = accept(srv, NULL, NULL);
        if (c < 0) continue;
        int h = open(dev, O_RDWR | O_NOCTTY);
        if (h < 0) {
            perror(dev);
            close(c);
            continue;
        }
        unsigned char buf[512];
        for (;;) {
            struct pollfd p[2] = {{h, POLLIN, 0}, {c, POLLIN, 0}};
            if (poll(p, 2, -1) < 0) break;
            if (p[0].revents & POLLIN) {
                ssize_t n = read(h, buf, sizeof buf);
                if (n <= 0) break;
                if (write(c, buf, n) != n) break;
            }
            if (p[1].revents & (POLLIN | POLLHUP | POLLERR)) {
                ssize_t n = read(c, buf, sizeof buf);
                if (n <= 0) break;
                if (write(h, buf, n) != n) break;
            }
        }
        close(h);
        close(c);
    }
}
