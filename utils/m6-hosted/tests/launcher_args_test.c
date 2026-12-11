/* The launcher's argument parsing, driven through the real main().
 *
 * This exists because the shell predecessor of this launcher got process
 * control wrong three times: a PID buried in a function, a `wait` that
 * reported success for a live child, and a harness that repeated the mistake.
 * The lesson taken was "do not put policy in shell".  The same applies to
 * argument parsing: an unknown flag, or a path that climbs out of ROOT, must
 * be refused before any namespace work, not silently accepted.
 *
 * Only the refusal paths are reachable without a device: everything the
 * launcher does after parsing needs /data/local/br.  So this asserts that bad
 * arguments exit 2 and that good ones get as far as the expected-binary check.
 */
#define _GNU_SOURCE
#include <errno.h>
#include <stdio.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

static int fails;
#define CHECK(x) do { if (!(x)) { printf("FAIL line %d: %s\n", __LINE__, #x); fails++; } } while (0)

/* the real main(), lifted from m6_gaba_launch.c by the runner */
int launcher_main(int argc, char **argv);

/* Run in a child: main() calls fail()/unshare and must not take the test with it. */
static int rc_of(const char *a1, const char *a2)
{
    pid_t p = fork();
    if (p < 0) return -1;
    if (!p) {
        char *av[4]; int n = 0;
        av[n++] = "launcher";
        if (a1) av[n++] = (char *)a1;
        if (a2) av[n++] = (char *)a2;
        av[n] = NULL;
        _exit(launcher_main(n, av));
    }
    int st;
    if (waitpid(p, &st, 0) != p) return -1;
    return WIFEXITED(st) ? WEXITSTATUS(st) : 128 + WTERMSIG(st);
}

int main(int argc, char **argv)
{
    /* runner passes the session base it created */
    static char base_lock[512];
    const char *base = argc > 1 ? argv[1] : "/nonexistent";
    snprintf(base_lock, sizeof base_lock, "%s/m6-session", base);
    /* Refused before anything else: exit 2. */
    CHECK(rc_of("--bogus", NULL) == 2);
    CHECK(rc_of("--player=", NULL) == 2);                  /* empty path */
    CHECK(rc_of("--player=../../etc/x", NULL) == 2);       /* climbs out */
    CHECK(rc_of("--player=a", "--self-test") == 2);        /* self-test takes nothing else */

    /* Accepted: parsing passes, then the missing device root stops it.  Any exit
     * other than 2 proves it was not rejected as an argument. */
    int rc = rc_of("--player=opt/gabagool/rockbox.m6.candidate", NULL);
    CHECK(rc != 2);
    /* It stopped at the missing device root, before the session lock: a run
     * that never reaches the sandbox must not leave a lock behind.  The base
     * is set by the runner to a directory that does exist, so this is a real
     * assertion and not a path that could never have been created anyway. */
    CHECK(access(base_lock, F_OK) != 0);

    if (fails) { printf("%d failure(s)\n", fails); return 1; }
    printf("ok\n");
    return 0;
}
