/* Host regression: exercise the real launcher wait/forward path without M6 devices. */
#define main m6_launcher_real_main
#include "../m6_gaba_launch.c"
#undef main

static int inherited_signals(void) {
    signal(SIGCHLD,SIG_IGN);
    sigset_t term,original,blocked,previous,now;
    sigemptyset(&term);sigaddset(&term,SIGTERM);
    if (sigprocmask(SIG_BLOCK,&term,&original) < 0) fail("test inherit TERM");
    prepare_signals(&blocked,&previous);
    struct sigaction sa;
    if (sigaction(SIGCHLD,NULL,&sa) < 0 || sa.sa_handler != SIG_DFL) return 1;
    pid_t child = fork();
    if (child < 0) fail("fork ignored SIGCHLD");
    if (!child) _exit(80);
    watch_child(child);
    if (sigprocmask(SIG_UNBLOCK,&blocked,NULL) < 0 ||
        sigprocmask(SIG_BLOCK,NULL,&now) < 0 || sigismember(&now,SIGTERM) ||
        wait_child(child) != 80) return 1;
    if (sigprocmask(SIG_SETMASK,&original,NULL) < 0) fail("test restore mask");
    return 0;
}

int main(void) {
    if (inherited_signals()) return 1;
    for (int code = 80; code <= 81; code++) {
        pid_t child = fork();
        if (child < 0) fail("fork normal child");
        if (!child) _exit(code);
        watch_child(child);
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
    watch_child(child);
    int rc = wait_child(child), status;
    if (waitpid(sender,&status,0) != sender || !WIFEXITED(status) ||
        rc != 137 || kill(child,0) == 0 || errno != ESRCH) return 1;

    int ready[2];
    if (pipe2(ready,O_CLOEXEC) < 0) fail("test pipe");
    sigset_t blocked,previous;
    sigemptyset(&blocked);sigaddset(&blocked,SIGTERM);
    if (sigprocmask(SIG_BLOCK,&blocked,&previous) < 0) fail("test block");
    child = fork();
    if (child < 0) fail("fork handshake child");
    if (!child) {
        close(ready[0]);
        prctl(PR_SET_PDEATHSIG,SIGKILL);
        usleep(500000);
        write(ready[1],"R",1);
        _exit(0);
    }
    close(ready[1]);watch_child(child);
    sender = fork();
    if (sender < 0) fail("fork handshake sender");
    if (!sender) { usleep(100000); kill(getppid(),SIGTERM); _exit(0); }
    if (sigprocmask(SIG_SETMASK,&previous,NULL) < 0) fail("test unblock");
    char marker;ssize_t n;
    do n=read(ready[0],&marker,1);while(n<0 && errno==EINTR);
    close(ready[0]);
    rc=wait_child(child);
    if (waitpid(sender,&status,0) != sender || n != 0 || rc != 137) return 1;
    puts("launcher wait: exit80/81, TERM-ignoring child, TERM during handshake OK");
    return 0;
}
