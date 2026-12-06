/* Host regression: exercise the real launcher wait/forward path without M6 devices. */
#define main m6_launcher_real_main
#include "../m6_gaba_launch.c"
#undef main

int main(void) {
    for (int code = 80; code <= 81; code++) {
        pid_t child = fork();
        if (child < 0) fail("fork normal child");
        if (!child) _exit(code);
        if (wait_child(child) != code) return 1;
    }
    pid_t child = fork();
    if (child < 0) fail("fork stuck child");
    if (!child) {
        if (prctl(PR_SET_PDEATHSIG,SIGKILL) < 0) _exit(2);
        signal(SIGTERM,SIG_IGN);
        for (;;) pause();
    }
    pid_t sender = fork();
    if (sender < 0) fail("fork sender");
    if (!sender) { usleep(100000); kill(getppid(),SIGTERM); _exit(0); }
    int rc = wait_child(child), status;
    if (waitpid(sender,&status,0) != sender || !WIFEXITED(status) ||
        rc != 137 || kill(child,0) == 0 || errno != ESRCH) return 1;
    puts("launcher wait: exit80, exit81, TERM-ignoring child SIGKILL/reap OK");
    return 0;
}
