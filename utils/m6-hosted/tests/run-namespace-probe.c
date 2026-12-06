/* M6 test-only lifecycle driver. Owns the probe directly; never signals PID 1.
   Mode 1 runs the probe as a normal child, TERM is sent only to that child and
   the driver reaps it. Mode 2 SIGKILLs the probe parent and verifies the
   namespace PID 1 (its child) disappears before the probe's 10s alarm. */
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#define PROBE "/run/m6-lifecycle-probe.stage"

static long long ms(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return (long long)t.tv_sec * 1000 + t.tv_nsec / 1000000;
}
static void fail(const char *s) { perror(s); _exit(1); }
static void slurp(int fd) {
    char buf[512];
    ssize_t n;
    while ((n = read(fd, buf, sizeof buf)) > 0) {
        if (write(STDOUT_FILENO, buf, n) < 0) { }
    }
    close(fd);
}
int main(int argc, char **argv) {
    if (argc != 2 || (strcmp(argv[1], "--device") && strcmp(argv[1], "--parent-kill"))) {
        fprintf(stderr, "usage: %s --device|--parent-kill\n", argv[0]);
        return 2;
    }
    int kill_parent = !strcmp(argv[1], "--parent-kill");
    if (access(PROBE, X_OK)) fail(PROBE);
    int devnull = open("/dev/null", O_RDONLY);
    if (devnull >= 0) { dup2(devnull, 0); close(devnull); }
    int out[2];
    if (pipe(out) < 0) fail("pipe");
    long long t0 = ms();
    pid_t p = fork();
    if (p < 0) fail("fork");
    if (!p) {
        close(out[0]);
        dup2(out[1], 1);
        dup2(out[1], 2);
        close(out[1]);
        execl(PROBE, PROBE, argv[1], (char *)NULL);
        _exit(127);
    }
    close(out[1]);
    if (!kill_parent) {
        long long polls = 0;
        while (ms() - t0 < 300) { usleep(10000); polls++; }
        fprintf(stderr, "driver alive %lld polls, TERM -> child %d only\n",
                polls, (int)p);
        if (kill(p, SIGTERM) < 0) fail("term");
        int st;
        if (waitpid(p, &st, 0) != p) fail("waitpid");
        long long elapsed = ms() - t0;
        int ok = WIFEXITED(st) && WEXITSTATUS(st) == 0 && elapsed > 200;
        printf("M6_DRIVER_%s mode=device exit=%d elapsed=%lldms\n",
               ok ? "PASS" : "FAIL", WIFEXITED(st) ? WEXITSTATUS(st) : -1, elapsed);
        slurp(out[0]);
        unlink(PROBE);
        return ok ? 0 : 1;
    }
    /* Parent-death: find child id, wait for READY, SIGKILL only that exact probe. */
    char child[32] = "";
    int ready = 0;
    char seen[8192];
    size_t used = 0;
    if (fcntl(out[0], F_SETFL, O_NONBLOCK) < 0) fail("nonblock");
    while (ms() - t0 < 2000) {
        char buf[512];
        ssize_t n = read(out[0], buf, sizeof buf);
        if (n > 0) {
            if (used + n < sizeof seen) { memcpy(seen + used, buf, n); used += n; }
            seen[used] = 0;
            char *s = strstr(seen, "M6_PROBE_READY ");
            if (s && sscanf(s, "M6_PROBE_READY parent=%*d child=%31s", child) == 1) ready = 1;
        }
        if (ready) break;
        usleep(10000);
    }
    if (!ready) {
        kill(p, SIGKILL);
        waitpid(p, NULL, 0);
        printf("M6_DRIVER_FAIL mode=parent-kill no READY\n");
        return 1;
    }
    printf("child=%s\n", child);
    if (kill(p, SIGKILL) < 0) fail("kill parent");
    int st;
    if (waitpid(p, &st, 0) != p) fail("waitpid");
    int parent_ok = WIFSIGNALED(st) && WTERMSIG(st) == SIGKILL;
    long long deadline = t0 + 9000;
    char cpath[64];
    snprintf(cpath, sizeof cpath, "/proc/%s/status", child);
    while (access(cpath, F_OK) == 0 && ms() < deadline) usleep(50000);
    int gone = access(cpath, F_OK) != 0;
    printf("M6_DRIVER_%s mode=parent-kill parent=%s child_gone=%d elapsed=%lldms\n",
           parent_ok && gone ? "PASS" : "FAIL", parent_ok ? "SIGKILL" : "other",
           gone, ms() - t0);
    slurp(out[0]);
    unlink(PROBE);
    return parent_ok && gone ? 0 : 1;
}
