/* M6-only isolated PID-namespace lifecycle probe; never starts the player. */
#define main m6_launcher_real_main
#include "../m6_gaba_launch.c"
#undef main

static void probe_alarm(int sig) { (void)sig; _exit(124); }

int main(int argc,char **argv) {
    int parent_kill=argc==2 && !strcmp(argv[1],"--parent-kill");
    if(argc!=2 || (strcmp(argv[1],"--device") && !parent_kill))return 2;
    struct sigaction alrm={.sa_handler=SIG_DFL};
    sigemptyset(&alrm.sa_mask);
    if(sigaction(SIGALRM,&alrm,NULL)<0)fail("probe alarm default");
    sigset_t alarm_mask;
    sigemptyset(&alarm_mask);sigaddset(&alarm_mask,SIGALRM);
    if(sigprocmask(SIG_UNBLOCK,&alarm_mask,NULL)<0)fail("probe alarm unblock");
    alarm(12);
    int ready[2];if(pipe2(ready,O_CLOEXEC)<0)fail("probe pipe");
    sigset_t blocked,previous;
    prepare_signals(&blocked,&previous);
    if(unshare(CLONE_NEWPID)<0)fail("probe unshare");
    pid_t child=fork();if(child<0)fail("probe child");
    if(!child) {
        close(ready[0]);
        alrm.sa_handler=probe_alarm;
        if(sigaction(SIGALRM,&alrm,NULL)<0)fail("probe child alarm");
        alarm(10);
        if(sigprocmask(SIG_SETMASK,&previous,NULL)<0)fail("probe child mask");
        gid_t media_rw=1023;
        if(setgroups(1,&media_rw)<0 || setgid(media_rw)<0)fail("probe gid");
        struct __user_cap_header_struct h={.version=_LINUX_CAPABILITY_VERSION_3,.pid=0};
        struct __user_cap_data_struct caps[2]={{0},{0}};
        if(syscall(SYS_capset,&h,caps)<0)fail("probe capset");
        if(prctl(PR_SET_PDEATHSIG,SIGKILL)<0)fail("probe pdeath");
        signal(SIGTERM,SIG_IGN);
        int death=0;
        if(getpid()!=1 || getppid()!=0 ||
           prctl(PR_GET_PDEATHSIG,&death)<0 || death!=SIGKILL)fail("probe identity");
        if(write(ready[1],"R",1)!=1)fail("probe ready");
        for(;;)pause();
    }
    close(ready[1]);watch_child(child);
    if(sigprocmask(SIG_UNBLOCK,&blocked,NULL)<0)fail("probe unblock");
    char marker;ssize_t n;
    do n=read(ready[0],&marker,1);while(n<0 && errno==EINTR);
    close(ready[0]);
    if(n!=1 || marker!='R')fail("probe handshake");
    fprintf(stderr,"M6_PROBE_READY parent=%ld child=%ld child_ns=1 pdeath=SIGKILL\n",
            (long)getpid(),(long)child);
    if(parent_kill)for(;;)pause();
    int rc=wait_child(child);
    if(rc!=137 || kill(child,0)==0 || errno!=ESRCH)
        fail("probe reap");
    puts("M6_PROBE_PASS TERM-ignoring PID1 killed and reaped, rc=137");
    return 0;
}
