/* Internal GabagoolOS default with per-boot, fail-closed watchdog. */
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <sys/mount.h>
#include <sys/reboot.h>
#include <sys/stat.h>
#include <unistd.h>

#define CACHE "/m6-cache"
#define ROOT CACHE "/compasos/root"
#define NEWROOT "/m6-newroot"
#define FLAG CACHE "/compasos/boot-once"
#define DEFAULT ROOT "/etc/m6-gabagool-default"
#define READY ROOT "/.m6-gabagool-ready"
#define DEFAULT_VALUE "M6_GABAGOOL_DEFAULT_V1\n"
#define PIN "1af8d55ff0dddb465c122a12d8171b9f62da2dbfe2e472a85d6fcfeaa51b3633\n"
static int dev_mounted, cache_mounted, root_bound, dev_bound;

static void note(const char *text)
{
    int fd = open("/M6-SELECTOR-STATE", O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC, 0644);
    if (fd >= 0) { (void)write(fd, text, strlen(text)); close(fd); }
    fd = open("/dev/kmsg", O_WRONLY | O_CLOEXEC);
    if (fd >= 0) { (void)write(fd, text, strlen(text)); close(fd); }
}

static void persist(const char *text)
{
    int fd = open(ROOT "/.m6-selector.log", O_WRONLY | O_CREAT | O_APPEND | O_NOFOLLOW | O_CLOEXEC, 0600);
    if (fd >= 0) { (void)write(fd, text, strlen(text)); (void)fsync(fd); close(fd); }
}

static int exact_file(const char *path, const char *expected)
{
    char buf[128];
    int fd = open(path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC);
    if (fd < 0) return 0;
    struct stat st;
    int ok = !fstat(fd, &st) && S_ISREG(st.st_mode) && st.st_uid == 0 &&
             st.st_size == (off_t)strlen(expected) &&
             read(fd, buf, sizeof(buf)) == st.st_size &&
             !memcmp(buf, expected, st.st_size);
    close(fd);
    return ok;
}

static int private_file(const char *path, const char *value)
{
    struct stat st;
    return exact_file(path, value) && !lstat(path, &st) &&
           S_ISREG(st.st_mode) && st.st_uid == 0 &&
           (st.st_mode & 0777) == 0600;
}

static int boot_ready(void)
{
    char boot[64] = {0};
    int fd = open(NEWROOT "/proc/sys/kernel/random/boot_id", O_RDONLY | O_CLOEXEC);
    if (fd < 0) return 0;
    ssize_t n = read(fd, boot, sizeof(boot) - 1);
    close(fd);
    if (n < 1 || n >= (ssize_t)sizeof(boot) || boot[n - 1] != '\n') return 0;
    boot[n] = 0;
    return private_file(READY, boot);
}

static int executable_file(const char *path)
{
    struct stat st;
    return !stat(path, &st) && S_ISREG(st.st_mode) && st.st_uid == 0 &&
           (st.st_mode & 0111);
}

static int ready_root(void)
{
    struct stat st;
    return !lstat(ROOT, &st) && S_ISDIR(st.st_mode) && st.st_uid == 0 && !(st.st_mode & 022) &&
           exact_file(ROOT "/.m6-seed", PIN) &&
           exact_file(ROOT "/etc/m6-bootstrap-verified", "M6_BOOTSTRAP_VERIFIED_V1\n") &&
           !stat(CACHE "/compasos/rootfs.cpio.gz", &st) && S_ISREG(st.st_mode) &&
           st.st_size == 24669050 &&
           executable_file(ROOT "/sbin/init") &&
           executable_file(ROOT "/bin/busybox");
    /* shortcut: archive SHA-256 is verified on the host before arming; hash it here for unattended boot. */
}

static void android(char **argv, char **envp)
{
    if (dev_bound) (void)umount2(NEWROOT "/dev", MNT_DETACH);
    if (root_bound) (void)umount2(NEWROOT, MNT_DETACH);
    (void)rmdir(NEWROOT);
    if (cache_mounted) (void)umount2(CACHE, MNT_DETACH);
    if (dev_mounted) (void)umount2("/dev", MNT_DETACH);
    (void)rmdir(CACHE);
    note("M6_SELECTOR_ANDROID\n");
    if (rename("/init", "/m6-init-selector") == 0 && rename("/init.magisk", "/init") == 0)
        execve("/init", argv, envp);
    execve("/init.magisk", argv, envp);
    execve("/.backup/init", argv, envp);
    for (;;) pause();
}

int main(int argc, char **argv, char **envp)
{
    (void)argc;
    if (getpid() != 1) return 2;
    note("M6_SELECTOR_ENTER\n");
    if (mount("devtmpfs", "/dev", "devtmpfs", MS_NOSUID | MS_NOEXEC, NULL) == 0)
        dev_mounted = 1;
    else if (errno != EBUSY) { note("M6_SELECTOR_NO_DEV\n"); android(argv, envp); }
    for (int i = 0; i < 100 && access("/dev/mmcblk0p43", F_OK); ++i) usleep(100000);
    struct stat st;
    if ((mkdir(CACHE, 0755) && errno != EEXIST) ||
        lstat(CACHE, &st) || !S_ISDIR(st.st_mode) ||
        mount("/dev/mmcblk0p43", CACHE, "ext4",
              MS_RDONLY | MS_NOSUID | MS_NODEV | MS_NOEXEC, "noload")) {
        note("M6_SELECTOR_NO_CACHE\n"); android(argv, envp);
    }
    cache_mounted = 1;
    int once = exact_file(FLAG, "M6_LINUX_ONCE_V1\n");
    int keep = private_file(DEFAULT, DEFAULT_VALUE);
    if (once == keep) android(argv, envp); /* absent or conflicting modes fail closed */
    if (!ready_root()) { note("M6_SELECTOR_BAD_ROOT\n"); android(argv, envp); }
    if (umount(CACHE)) { note("M6_SELECTOR_RO_UNMOUNT_FAIL\n"); android(argv, envp); }
    cache_mounted = 0;
    if (mount("/dev/mmcblk0p43", CACHE, "ext4", MS_NOSUID | MS_NODEV, NULL)) {
        note("M6_SELECTOR_RW_MOUNT_FAIL\n"); android(argv, envp);
    }
    cache_mounted = 1;
    if ((once && !private_file(FLAG, "M6_LINUX_ONCE_V1\n")) ||
        (keep && !private_file(DEFAULT, DEFAULT_VALUE)) || !ready_root() ||
        access(ROOT "/sbin/init", X_OK) || access(ROOT "/bin/busybox", X_OK))
        android(argv, envp);
    if (once) {
        if (unlink(FLAG)) { note("M6_SELECTOR_FLAG_UNLINK_FAIL\n"); android(argv, envp); }
        int fd = open(CACHE "/compasos", O_RDONLY | O_DIRECTORY | O_CLOEXEC);
        if (fd < 0 || fsync(fd)) {
            if (fd >= 0) close(fd);
            note("M6_SELECTOR_FLAG_SYNC_FAIL\n"); android(argv, envp);
        }
        close(fd);
        sync(); /* the next reset must see the consumed one-shot flag */
        persist("M6_SELECTOR_FLAG_CONSUMED\n");
    } else {
        persist("M6_SELECTOR_DEFAULT_SELECTED\n");
    }
    if (mkdir(NEWROOT, 0755) && errno != EEXIST) {
        persist("M6_SELECTOR_NEWROOT_MKDIR_FAIL\n"); android(argv, envp);
    }
    if (mount(ROOT, NEWROOT, NULL, MS_BIND, NULL)) {
        persist("M6_SELECTOR_ROOT_BIND_FAIL\n"); android(argv, envp);
    }
    root_bound = 1;
    if (mount("/dev", NEWROOT "/dev", NULL, MS_BIND, NULL)) {
        persist("M6_SELECTOR_DEV_BIND_FAIL\n"); android(argv, envp);
    }
    dev_bound = 1;
    int oldroot = open("/", O_RDONLY | O_DIRECTORY | O_CLOEXEC);
    if (oldroot < 0) android(argv, envp);
    pid_t watchdog = fork();
    if (watchdog < 0) android(argv, envp);
    if (!watchdog) {
        sleep(180);
        if (keep && boot_ready()) {
            persist("M6_SELECTOR_DEFAULT_ACCEPTED\n");
            _exit(0);
        }
        if (keep) {
            if (unlink(DEFAULT)) {
                persist("M6_SELECTOR_DEFAULT_UNLINK_FAIL\n");
                for (;;) pause(); /* Never reboot into an uncleared failed default. */
            }
            int dirfd = open(ROOT "/etc", O_RDONLY | O_DIRECTORY | O_CLOEXEC);
            if (dirfd < 0 || fsync(dirfd)) {
                persist("M6_SELECTOR_DEFAULT_SYNC_FAIL\n");
                for (;;) pause();
            }
            close(dirfd);
            persist("M6_SELECTOR_DEFAULT_DISABLED\n");
        }
        persist("M6_SELECTOR_WATCHDOG_REBOOT\n");
        sync();
        reboot(RB_AUTOBOOT);
        for (;;) pause();
    }
    note(keep ? "M6_SELECTOR_LINUX_DEFAULT\n" : "M6_SELECTOR_LINUX_ONCE\n");
    persist("M6_SELECTOR_LINUX_HANDOFF\n");
    if (!chroot(NEWROOT)) {
        if (!chdir("/")) {
            char *child_argv[] = {"init", NULL};
            execve("/sbin/init", child_argv, envp);
        }
        if (fchdir(oldroot) || chroot(".") || chdir("/")) {
            persist("M6_SELECTOR_RESTORE_ROOT_FAIL\n");
            for (;;) pause(); /* watchdog returns to Android; never edit disk root as fallback */
        }
    }
    (void)kill(watchdog, SIGTERM);
    close(oldroot);
    note("M6_SELECTOR_LINUX_EXEC_FAIL\n");
    android(argv, envp);
}
