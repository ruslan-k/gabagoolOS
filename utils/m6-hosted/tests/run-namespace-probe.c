/* M6 test-only lifecycle driver. Owns the probe directly; never signals PID 1.
   --device: TERM the probe, which must SIGKILL+reap its namespace PID 1.
   --parent-kill: SIGKILL the probe; its namespace PID 1 must vanish via PDEATHSIG.
   --selfcheck: exercise inherited-SIGCHLD race, bad READY line and timeout. */
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#define PROBE "/run/m6-lifecycle-probe.stage"

static void fail(const char *s) { perror(s); _exit(1); }

static int normalize_children(void) {
    struct sigaction sa = {.sa_handler = SIG_DFL};
    sigemptyset(&sa.sa_mask);
    if (sigaction(SIGCHLD, &sa, NULL) < 0) fail("reset SIGCHLD");
    sigset_t s;
    sigemptyset(&s); sigaddset(&s, SIGCHLD);
    if (sigprocmask(SIG_UNBLOCK, &s, NULL) < 0) fail("unblock SIGCHLD");
    return 0;
}

static long long elapsed_ms(long long start) {
    struct timespec t;
    if (clock_gettime(CLOCK_MONOTONIC, &t) < 0) fail("clock_gettime");
    return (long long)t.tv_sec * 1000 + t.tv_nsec / 1000000 - start;
}

static pid_t wait_exact(pid_t p, int *status) {
    for (;;) {
        pid_t r = waitpid(p, status, 0);
        if (r == p) return r;
        if (r < 0 && errno == EINTR) continue;
        return r;
    }
}

static int wait_exited(pid_t p) {
    int st;
    if (wait_exact(p, &st) < 0) fail("waitpid");
    return st;
}

static int parse_ready(const char *buf, pid_t parent) {
    const char *s = buf;
    while ((s = strstr(s, "M6_PROBE_READY ")) != NULL) {
        long long par = -1, child = -1, ns = -1;
        if (sscanf(s, "M6_PROBE_READY parent=%lld child=%lld child_ns=%lld pdeath=SIGKILL",
                   &par, &child, &ns) == 3 &&
            par == (long long)parent && child > 1 && ns == 1)
            return (int)child;
        s++;
    }
    return 0;
}

/* Self-check: inherited SIGCHLD ignore must not break exact-PID lifetime. */
static int selfcheck(void) {
    struct sigaction ign = {.sa_handler = SIG_IGN};
    sigemptyset(&ign.sa_mask);
    if (sigaction(SIGCHLD, &ign, NULL) < 0) fail("selfcheck ignore");
    normalize_children();
    struct timespec t0;
    if (clock_gettime(CLOCK_MONOTONIC, &t0) < 0) fail("selfcheck clock");
    pid_t p = fork();
    if (p < 0) fail("selfcheck fork");
    if (!p) { usleep(300000); _exit(80); }
    if (parse_ready("M6_PROBE_READY parent=1 child=2 child_ns=1 pdeath=SIGKILL\n", 9)) {
        fprintf(stderr, "selfcheck: wrong parent accepted\n");
        return 1;
    }
    if (!parse_ready("noise\nM6_PROBE_READY parent=7 child=8 child_ns=1 pdeath=SIGKILL\n", 7)) {
        fprintf(stderr, "selfcheck: valid READY rejected\n");
        return 1;
    }
    int st = wait_exited(p);
    if (!WIFEXITED(st) || WEXITSTATUS(st) != 80) {
        fprintf(stderr, "selfcheck: wait status %d\n", st);
        return 1;
    }
    puts("driver selfcheck: SIGCHLD ignored reset, bad READY rejected, exact wait OK");
    return 0;
}

int main(int argc, char **argv) {
    if (argc != 2) return 2;
    if (!strcmp(argv[1], "--selfcheck")) return selfcheck() ? 1 : 0;
    int kill_parent = !strcmp(argv[1], "--parent-kill");
    if (!kill_parent && strcmp(argv[1], "--device")) return 2;
    normalize_children();
    if (access(PROBE, X_OK)) { perror(PROBE); return 2; }
    struct timespec t0;
    if (clock_gettime(CLOCK_MONOTONIC, &t0) < 0) fail("clock_gettime");
    long long start = (long long)t0.tv_sec * 1000 + t0.tv_nsec / 1000000;
    int out[2];
    if (pipe(out) < 0) fail("pipe");
    int devnull = open("/dev/null", O_RDONLY);
    if (devnull < 0) fail("open /dev/null");
    pid_t p = fork();
    if (p < 0) fail("fork");
    if (!p) {
        close(out[0]);
        dup2(devnull, 0); dup2(out[1], 1); dup2(out[1], 2);
        close(out[1]); close(devnull);
        execl(PROBE, PROBE, argv[1], (char *)NULL);
        _exit(127);
    }
    close(out[1]); close(devnull);
    char seen[8192];
    size_t used = 0;
    int child = 0, ready = 0, result = 1;
    if (fcntl(out[0], F_SETFL, O_NONBLOCK) < 0) fail("nonblock");
    while (elapsed_ms(start) < 1000) {
        char buf[512];
        ssize_t n = read(out[0], buf, sizeof buf);
        if (n > 0) {
            if (used + (size_t)n < sizeof seen) { memcpy(seen + used, buf, (size_t)n); used += (size_t)n; }
            seen[used] = 0;
            child = parse_ready(seen, p);
            if (child) {
                ready = 1;
                if (kill_parent || kill(p, SIGTERM) == 0) break;
            }
        }
        usleep(10000);
    }
    if (!kill_parent && !ready) {
        kill(p, SIGKILL);
        wait_exited(p);
        goto cleanup;
    }
    if (kill_parent) {
        char path[64];
        if (!ready) { kill(p, SIGKILL); wait_exited(p); goto cleanup; }
        snprintf(path, sizeof path, "/proc/%d/status", child);
        if (access(path, F_OK) < 0) { kill(p, SIGKILL); wait_exited(p); goto cleanup; }
        if (kill(p, SIGKILL) < 0) fail("kill probe");
    }
    {
        int st = wait_exited(p);
        long long ms = elapsed_ms(start);
        int parent_ok = kill_parent ? (WIFSIGNALED(st) && WTERMSIG(st) == SIGKILL)
                                    : (WIFEXITED(st) && WEXITSTATUS(st) == 0);
        if (!parent_ok) {
            fprintf(stderr, "M6_DRIVER_FAIL device parent_ok=%d ms=%lld status=%d\n", parent_ok, ms, st);
            goto cleanup;
        }
        if (kill_parent) {
            char path[64];
            snprintf(path, sizeof path, "/proc/%d/status", child);
            while (elapsed_ms(start) < 9000) {
                if (access(path, F_OK) < 0) {
                    if (errno == ENOENT) { result = 0; break; }
                    goto cleanup;
                }
                usleep(20000);
            }
        } else {
            const char *s = strstr(seen, "M6_PROBE_PASS TERM-ignoring PID1 killed and reaped, rc=137");
            if (!s) {
                char buf[512];
                ssize_t n;
                while ((n = read(out[0], buf, sizeof buf)) > 0) {
                    if (used + (size_t)n < sizeof seen) { memcpy(seen + used, buf, (size_t)n); used += (size_t)n; }
                }
                seen[used] = 0;
                s = strstr(seen, "M6_PROBE_PASS TERM-ignoring PID1 killed and reaped, rc=137");
            }
            result = s ? 0 : 1;
        }
        printf("M6_DRIVER_%s mode=%s parent=%s child=%d elapsed=%lldms\n",
               result ? "FAIL" : "PASS", argv[1],
               kill_parent ? "SIGKILL" : "exit=0", child, ms);
    }
cleanup:
    {
        char buf[4096];
        ssize_t n;
        while ((n = read(out[0], buf, sizeof buf)) > 0) {
            if (write(STDOUT_FILENO, buf, (size_t)n) < 0) break;
        }
    }
    close(out[0]);
    if (unlink(PROBE) < 0 && errno != ENOENT) fprintf(stderr, "unlink: %s\n", strerror(errno));
    return result;
}
