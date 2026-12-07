/* GabagoolOS hosted M6 launcher: private PID/mount/UTS namespaces, no capabilities.
 * Derived from CompasOS m6_chroot.c (GPL-3.0-only); never touches boot slots. */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <grp.h>
#include <linux/capability.h>
#include <limits.h>
#include <sched.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mount.h>
#include <sys/statfs.h>
#include <sys/prctl.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <sys/syscall.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <unistd.h>

#define ROOT "/data/local/br"
/* Keep only the two root-opened backlight nodes writable after cap drop. */
#define M6_BRIGHTNESS_FD 70
#define M6_POWER_FD 71
static volatile sig_atomic_t child_pid;
static void fail(const char *s) { perror(s);_exit(1); }
/* Namespace PID 1 can ignore TERM; stop it before waitid can block. */
static void stop_child(int sig) {
    int saved_errno=errno;
    (void)sig;
    if(child_pid>0)kill(child_pid,SIGKILL);
    errno=saved_errno;
}
static void watch_child(pid_t p) {
    child_pid=p;
    struct sigaction sa={.sa_handler=stop_child};
    sigemptyset(&sa.sa_mask);
    if(sigaction(SIGTERM,&sa,NULL)||sigaction(SIGINT,&sa,NULL)||
       sigaction(SIGHUP,&sa,NULL))fail("signal handler");
    fprintf(stderr,"M6_SANDBOX_CHILD=%ld\n",(long)p);
}
static int wait_child(pid_t p) {
    siginfo_t si={0};
    while(waitid(P_PID,p,&si,WEXITED|WNOWAIT)<0)if(errno!=EINTR)fail("waitid");
    child_pid=0; /* Zombie keeps its PID reserved until the final reap. */
    int status;
    while(waitpid(p,&status,0)<0)if(errno!=EINTR)fail("waitpid");
    return WIFEXITED(status)?WEXITSTATUS(status):128+WTERMSIG(status);
}
static void prepare_signals(sigset_t *blocked,sigset_t *previous) {
    struct sigaction chld={.sa_handler=SIG_DFL};
    sigemptyset(&chld.sa_mask);
    if(sigaction(SIGCHLD,&chld,NULL)<0)fail("reset SIGCHLD");
    sigemptyset(blocked);
    sigaddset(blocked,SIGTERM);sigaddset(blocked,SIGINT);sigaddset(blocked,SIGHUP);
    if(sigprocmask(SIG_BLOCK,blocked,previous)<0)fail("block signals");
}
static void directory(const char *s) {if(mkdir(s,0755)<0 && errno!=EEXIST)fail(s);}
static void join(char out[512],const char *s) {if(snprintf(out,512,ROOT"/%s",s)>=512)fail("path length");}
static void keep_backlight_fd(const char *path, int target) {
    char resolved[PATH_MAX];
    if(!realpath(path,resolved) || strncmp(resolved,"/sys/",5))fail("backlight path");
    int fd=open(resolved,O_WRONLY);if(fd<0)fail(path);
    if(fd!=target){if(dup2(fd,target)<0)fail("backlight fd");close(fd);}
}

int main(int argc,char **argv) {
    /* --player=REL runs a candidate inside the same sandbox, REL being a path
     * under ROOT.  Nothing else changes, so a candidate is checked exactly as
     * the installed player would be. */
    const char *player="opt/gabagool/rockbox.m6";
    int candidate_lock=0;
    int test=0,inject=0;
    for(int i=1;i<argc;i++) {
        if(!strcmp(argv[i],"--self-test"))test=1;
        else if(!strcmp(argv[i],"--keep-card"))inject=1;
        else if(!strncmp(argv[i],"--player=",9) && argv[i][9] && !strstr(argv[i]+9,".."))player=argv[i]+9;
        else return 2;
    }
    if(test && argc!=2)return 2;
    setvbuf(stdout,NULL,_IONBF,0);setvbuf(stderr,NULL,_IONBF,0);
    struct stat expected;
    char player_path[PATH_MAX];
    snprintf(player_path,sizeof player_path,ROOT"/%s",player);
    if(!test && (lstat(player_path,&expected) || !S_ISREG(expected.st_mode) ||
                 expected.st_uid != 0 || (expected.st_mode & 022))) fail("expected Gabagool binary");
    if(unshare(CLONE_NEWNS|CLONE_NEWPID|CLONE_NEWUTS)<0)fail("unshare");
    if(mount(NULL,"/",NULL,MS_REC|MS_PRIVATE,NULL)<0)fail("mount private");
    sigset_t blocked,previous;
    prepare_signals(&blocked,&previous);
    int ready[2];if(pipe2(ready,O_CLOEXEC)<0)fail("pipe");
    pid_t p=fork();if(p<0)fail("fork");
    if(p>0) {
        close(ready[1]);
        watch_child(p);
        if(sigprocmask(SIG_UNBLOCK,&blocked,NULL)<0)fail("unblock signals");
        char marker;ssize_t n;
        do n=read(ready[0],&marker,1);while(n<0 && errno==EINTR);
        close(ready[0]);
        if(n<0){kill(p,SIGKILL);fail("child ready");}
        int rc=wait_child(p);
        /* Released by the parent, which outlives any signal death of the child. */
        if(candidate_lock) rmdir("/data/m6-candidate-run");
        return rc;
    }
    close(ready[0]);
    if(sigprocmask(SIG_SETMASK,&previous,NULL)<0)fail("child signals");
    if(prctl(PR_SET_PDEATHSIG,SIGKILL)<0)fail("PDEATHSIG");
    char path[512];
    join(path,"dev");if(mount("tmpfs",path,"tmpfs",MS_NOSUID,"size=1m,mode=755")<0)fail("private dev");
    const char *dirs[]={"dev/graphics","dev/input","dev/snd"};
    for(unsigned i=0;i<sizeof dirs/sizeof *dirs;i++){join(path,dirs[i]);directory(path);}
    const char *nodes[]={"null","zero","random","urandom","ion","graphics/fb0","input/event0","input/event1","input/event2","snd/controlC0","snd/pcmC0D0p","snd/timer"};
    for(unsigned i=0;i<sizeof nodes/sizeof *nodes;i++) {
        char source[128];snprintf(source,sizeof source,"/dev/%s",nodes[i]);
        struct stat st;if(stat(source,&st)<0)fail(source);
        if(!S_ISCHR(st.st_mode)){errno=ENODEV;fail("non-character node");}
        char relative[160];snprintf(relative,sizeof relative,"dev/%s",nodes[i]);join(path,relative);
        if(mknod(path,S_IFCHR|0600,st.st_rdev)<0)fail(path);
    }
    join(path,"proc");if(mount("proc",path,"proc",MS_RDONLY|MS_NOSUID|MS_NODEV|MS_NOEXEC,NULL)<0)fail("private proc");
    join(path,"sys");if(mount("/sys",path,NULL,MS_BIND,NULL)<0)fail("bind sys");
    keep_backlight_fd("/sys/class/backlight/pwm_backlight/brightness",M6_BRIGHTNESS_FD);
    keep_backlight_fd("/sys/class/backlight/pwm_backlight/bl_power",M6_POWER_FD);
    if(mount(NULL,path,NULL,MS_BIND|MS_REMOUNT|MS_RDONLY|MS_NOSUID|MS_NODEV|MS_NOEXEC,NULL)<0)fail("readonly sys");
    /* Only the supplicant control directory crosses the sandbox; it may be empty at boot.
     * It is the host's own directory: made root:1023 0775 here so the gid-1023 player
     * can search it, and the supplicant, which rebuilds /run/ws every boot, must
     * write it the same way (umask 002 in m6-wifi-service.sh). */
    if(mkdir("/run/ws",0775)<0 && errno!=EEXIST)fail("host wifi ctrl dir");
    if(chown("/run/ws",0,1023)<0)fail("wifi ctrl owner");
    if(chmod("/run/ws",0775)<0)fail("wifi ctrl mode");
    join(path,"run");directory(path);
    join(path,"run/ws");directory(path);
    if(mount("/run/ws",path,NULL,MS_BIND,NULL)<0)fail("bind wifi ctrl");
    if(mount(NULL,path,NULL,MS_BIND|MS_REMOUNT|MS_RDONLY|MS_NOSUID|MS_NODEV|MS_NOEXEC,NULL)<0)fail("readonly wifi ctrl");
    /* Candidate sessions get their own writable /usr/data: settings, caches and
     * logs land in a scratch directory, so a test run cannot alter the user's
     * configuration or library.  The directory is created here, owned by the
     * player's gid, and is wiped only by whoever created it. */
    if(!test && strcmp(player, "opt/gabagool/rockbox.m6")) {
        const char *scratch = "/data/m6-candidate-data";
        /* One candidate at a time.  flock is unusable here (Android's sh gets
         * EBADF on it), and mkdir with EEXIST ignores the loser, so plain
         * mkdir is the test: EEXIST means another session holds it. */
        if(mkdir("/data/m6-candidate-run", 0700) < 0) {
            if(errno == EEXIST) fail("another candidate session is running");
            fail("candidate lock");
        }
        candidate_lock=1;
        if(mkdir(scratch, 0775) < 0 && errno != EEXIST) fail("candidate scratch dir");
        if(chown(scratch, 0, 1023) < 0) fail("candidate scratch owner");
        snprintf(path, sizeof path, ROOT "/usr/data");
        directory(path);
        snprintf(path, sizeof path, ROOT "/usr/data/tmp");
        directory(path);
        if(mount(scratch, path, NULL, MS_BIND, NULL) < 0) fail("bind candidate data");
    }
    /* Test hook: the RAM image mounts the card under the old root, where the
     * chroot hides it; bind it to the path the player expects first. The card
     * must be the real vfat mount: binding usr/data makes statfs() report
     * ext4 and system_init() refuses to start. */
    if(inject) {
        const char *src[] = { "/run/m6-sd", /* native p43 Linux carrier */
                              "/mnt/media_rw/external_sd", "/storage/sdcard1",
                              ROOT"/usr/data" };
        char p[512];
        int bound = 0;
        snprintf(p,sizeof p,ROOT"/data/mnt");directory(p);
        snprintf(p,sizeof p,ROOT"/data/mnt/sd_0");directory(p);
        for(unsigned i = 0; i < sizeof src / sizeof *src && !bound; i++) {
            struct statfs fs;
            if(statfs(src[i],&fs)==0 && fs.f_type==0x4d44 &&
               mount(src[i],p,NULL,MS_BIND,NULL)==0)
                bound = 1;
        }
        if(!bound) fail("bind card");
    }
    if(chroot(ROOT)<0 || chdir("/")<0)fail("chroot");
    /* Android mounts the SD as 0770 media_rw: keep only that group before capset. */
    gid_t media_rw=1023;
    if(setgroups(1,&media_rw)<0)fail("media_rw group");
    /* Player credentials lack supplementary groups on this device; the card's
     * 0770 directories require gid 1023 even after the capability drop. */
    if(setgid(media_rw)<0)fail("setgid media_rw");
    for(int cap=0;cap<64;cap++)if(prctl(PR_CAPBSET_DROP,cap)<0 && errno!=EINVAL)fail("drop bounding capability");
    struct __user_cap_header_struct h={.version=_LINUX_CAPABILITY_VERSION_3,.pid=0};
    struct __user_cap_data_struct caps[2]={{0},{0}};
    if(syscall(SYS_capset,&h,caps)<0)fail("capset");
    if(prctl(PR_SET_NO_NEW_PRIVS,1,0,0,0)<0)fail("NO_NEW_PRIVS");
    /* setgid clears PDEATHSIG: restore it only after all credential changes. */
    if(prctl(PR_SET_PDEATHSIG,SIGKILL)<0)fail("PDEATHSIG after credentials");
    if(write(ready[1],"R",1)!=1)fail("parent handshake");
    close(ready[1]);
    setenv("HOME","/usr/data",1);setenv("TMPDIR","/usr/data/tmp",1);
    setenv("PATH","/bin:/sbin:/usr/bin:/usr/sbin",1);
    if(test) {
        int deathsig=0;
        if(prctl(PR_GET_PDEATHSIG,&deathsig)<0 || deathsig!=SIGKILL)fail("PDEATHSIG lost");
        FILE *f=fopen("/proc/self/status","r");if(!f)fail("status");
        char line[256];int checked=0;unsigned long long bits;
        while(fgets(line,sizeof line,f)) {
            if(sscanf(line,"CapEff: %llx",&bits)==1 || sscanf(line,"CapBnd: %llx",&bits)==1) {
                fputs(line,stdout);if(bits!=0)fail("capabilities retained");checked++;
            }
        }
        fclose(f);
        gid_t group;
        if(checked!=2 || getpid()!=1 || getppid()!=0 || prctl(PR_GET_NO_NEW_PRIVS,0,0,0,0)!=1 ||
           getgroups(1,&group)!=1 || group!=media_rw)fail("namespace/capability/group check");
        struct stat st;struct statvfs fs;
        if(stat("/dev/mem",&st)==0 || stat("/dev/mmcblk0",&st)==0)fail("raw device exposed");
        if(statvfs("/sys",&fs)<0 || !(fs.f_flag&ST_RDONLY))fail("sys not readonly");
        if(statvfs("/run/ws",&fs)<0 || !(fs.f_flag&ST_RDONLY))fail("wifi ctrl not readonly");
        if(statvfs("/proc",&fs)<0 || !(fs.f_flag&ST_RDONLY))fail("proc not readonly");
        if(statvfs("/sys/class/backlight/pwm_backlight/brightness",&fs)<0 || !(fs.f_flag&ST_RDONLY))fail("brightness mount writable");
        if(fcntl(M6_BRIGHTNESS_FD,F_GETFL)<0 ||
           (fcntl(M6_BRIGHTNESS_FD,F_GETFL)&O_ACCMODE)!=O_WRONLY ||
           fcntl(M6_POWER_FD,F_GETFL)<0 ||
           (fcntl(M6_POWER_FD,F_GETFL)&O_ACCMODE)!=O_WRONLY)fail("backlight fds");
        if(statvfs("/sys/class/graphics/fb0/blank",&fs)<0 || !(fs.f_flag&ST_RDONLY))fail("blank sysfs writable");
        puts("M6_SANDBOX_SELF_TEST_OK pid=1 ppid=0 caps=0 no_new_privs=1 sys=ro proc=ro raw_devices=absent backlight=fds pdeath=SIGKILL");
        return 0;
    } else {
        /* The kernel-side musl via the ld-musl-armhf.so.1 symlink dies inside
         * _start (SEGV_ACCERR) on this firmware; loading the same libc
         * explicitly with a relative program path works. */
        char relative[PATH_MAX];
        snprintf(relative,sizeof relative,"./%s",player);
        execl("/lib/libc.so","libc.so",relative,(char *)NULL);
    }
    fail("exec");return 1;
}
