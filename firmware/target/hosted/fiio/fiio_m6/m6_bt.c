/***************************************************************************
 * Supervises the Bluetooth audio stack on the FiiO M6.
 *
 * The A2DP source is a separate process (BlueKitchen BTstack, posix-h4 port)
 * because its licence cannot be linked into GPLv2 firmware. This file starts,
 * watches and stops it, so Bluetooth audio is a feature rather than a script.
 *
 * Rules, each learned on this device:
 *  - One owner of /dev/scsc_h4_0. A second stack gets EBUSY.
 *  - The node does not survive a boot: /dev in the Linux root is an empty
 *    tmpfs, so the SCSC device (c 246 0) is made every session.
 *  - The child must die with us, or the next session cannot open the radio.
 *  - Nothing here may block the UI thread or the audio writer. Every wait is a
 *    WNOHANG poll driven from the UI tick; a stack stuck in the vendor driver's
 *    uninterruptible sleep must never freeze the player.
 ****************************************************************************/
#include "m6_bt.h"

#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <sys/prctl.h>
#include <sys/stat.h>
#include <sys/sysmacros.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#ifdef FIIO_M6_LINUX

#define BT_STACK_PATH    "/usr/data/m6-bt-a2dp"
#define BT_HCI_NODE      "/dev/scsc_h4_0"
#define BT_HCI_MAJOR     246
#define BT_HCI_MINOR     0
#define BT_LOG_PATH      "/usr/data/m6-bt.log"

#define BT_START_GRACE_MS  20000   /* radio may be slow to come back */
#define BT_STOP_GRACE_MS    1500   /* SIGTERM, then SIGKILL */
#define BT_LOG_POLL_MS       250
#define BT_LOG_CHUNK        4096

static pid_t bt_pid = -1;
static enum m6_bt_state bt_state = M6_BT_OFF;
static long bt_started_at;
static long bt_stop_deadline;
static bool bt_stopping;
static bool bt_kill_sent;

/* Log cursor and a line accumulator: a state word split across two reads
 * would otherwise be missed and leave the UI stale for the whole session. */
static off_t bt_log_off;
static char  bt_line[512];
static size_t bt_line_used;
static bool  bt_line_overflow;
static long  bt_log_next_poll;

static long now_ms(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (long)ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
}

/* Make the HCI node if this session has not got one. An existing node is
 * validated rather than trusted: a stale one with the wrong numbers fails much
 * later and looks like a driver fault. */
static int bt_ensure_node(void)
{
    struct stat st;
    if (stat(BT_HCI_NODE, &st) == 0)
    {
        if (S_ISCHR(st.st_mode) && major(st.st_rdev) == BT_HCI_MAJOR &&
            minor(st.st_rdev) == BT_HCI_MINOR)
            return 0;
        if (unlink(BT_HCI_NODE) < 0)
            return -1;
    }
    if (mknod(BT_HCI_NODE, S_IFCHR | 0666, makedev(BT_HCI_MAJOR, BT_HCI_MINOR)) < 0)
        return -1;
    chmod(BT_HCI_NODE, 0666);
    return 0;
}

static void bt_fold_line(const char *line)
{
    if (strstr(line, "Stream started"))        bt_state = M6_BT_STREAMING;
    else if (strstr(line, "pairing complete")) bt_state = M6_BT_CONNECTING;
    else if (strstr(line, "M6_AUTO_CONNECT"))  bt_state = M6_BT_CONNECTING;
    else if (strstr(line, "HCI_STATE_WORKING")) bt_state = M6_BT_IDLE;
    else if (strstr(line, "POWERON_FAILED"))   bt_state = M6_BT_FAILED;
    else if (strstr(line, "scsc"))             bt_state = M6_BT_FAILED;
}

static void bt_feed_log(const char *buf, size_t n)
{
    for (size_t i = 0; i < n; i++)
    {
        if (buf[i] == '\n')
        {
            if (!bt_line_overflow)      /* a truncated line says nothing sure */
            {
                bt_line[bt_line_used] = 0;
                bt_fold_line(bt_line);
            }
            bt_line_used = 0;
            bt_line_overflow = false;
        }
        else if (bt_line_used < sizeof bt_line - 1)
            bt_line[bt_line_used++] = buf[i];
        else
            bt_line_overflow = true;
    }
}

/* The child is ours and its words are stable, so folding its log is honest
 * here. A protocol pipe would be nicer and is noted in the backlog. */
static void bt_read_log(void)
{
    char buf[BT_LOG_CHUNK];
    int fd = open(BT_LOG_PATH, O_RDONLY);
    if (fd < 0)
        return;
    off_t end = lseek(fd, 0, SEEK_END);
    if (end < bt_log_off)               /* a new run truncated it */
        bt_log_off = 0;
    if (end - bt_log_off > (off_t)sizeof buf)
        bt_log_off = end - (off_t)sizeof buf;
    if (end > bt_log_off && lseek(fd, bt_log_off, SEEK_SET) == bt_log_off)
    {
        ssize_t n = read(fd, buf, sizeof buf);
        if (n > 0)
        {
            bt_log_off += n;
            bt_feed_log(buf, (size_t)n);
        }
    }
    close(fd);
}

bool m6_bt_start(void)
{
    /* One stack at a time, including while the previous one is being stopped:
     * an unreaped child still owns the radio. */
    if (bt_pid > 0)
        return false;

    if (bt_ensure_node() < 0 || access(BT_STACK_PATH, X_OK) < 0)
    {
        bt_state = M6_BT_FAILED;
        return false;
    }

    bt_log_off = 0;
    bt_line_used = 0;
    bt_line_overflow = false;
    bt_log_next_poll = 0;

    pid_t pid = fork();
    if (pid < 0)
    {
        bt_state = M6_BT_FAILED;
        return false;
    }
    if (pid == 0)
    {
        /* Parent death must take us with it: a surviving stack holds the radio
         * and the next session gets EBUSY until it is killed by hand. */
        prctl(PR_SET_PDEATHSIG, (unsigned long)SIGKILL, 0UL, 0UL, 0UL);
        if (getppid() == 1)             /* parent already gone */
            _exit(126);
        setsid();
        sigset_t none;
        sigemptyset(&none);
        sigprocmask(SIG_SETMASK, &none, NULL);

        int log = open(BT_LOG_PATH, O_WRONLY | O_CREAT | O_TRUNC, 0644);
        if (log >= 0)
        {
            dup2(log, 1);
            dup2(log, 2);
            close(log);
        }
        int devnull = open("/dev/null", O_RDONLY);
        if (devnull >= 0)
        {
            dup2(devnull, 0);
            close(devnull);
        }

        char *const argv[] = { (char *)BT_STACK_PATH, NULL };
        execv(BT_STACK_PATH, argv);
        _exit(127);
    }

    bt_pid = pid;
    bt_state = M6_BT_STARTING;
    bt_stopping = false;
    bt_kill_sent = false;
    bt_started_at = now_ms();
    return true;
}

/* Ask it to go; the reaping happens on the UI tick so this never waits. */
void m6_bt_stop(void)
{
    if (bt_pid <= 0 || bt_stopping)
        return;
    bt_stopping = true;
    bt_kill_sent = false;
    bt_stop_deadline = now_ms() + BT_STOP_GRACE_MS;
    kill(bt_pid, SIGTERM);
}

void m6_bt_poll(void)
{
    long now = now_ms();

    if (bt_pid <= 0)
        return;

    int status;
    pid_t r = waitpid(bt_pid, &status, WNOHANG);
    if (r == bt_pid || (r < 0 && errno == ECHILD))
    {
        bool was_stopping = bt_stopping;
        bt_pid = -1;
        bt_stopping = false;
        bt_kill_sent = false;
        bt_state = was_stopping ? M6_BT_OFF : M6_BT_FAILED;
        return;
    }
    if (r < 0)
        return;                         /* try again on the next tick */

    if (bt_stopping)
    {
        if (!bt_kill_sent && now >= bt_stop_deadline)
        {
            if (kill(bt_pid, SIGKILL) == 0 || errno == ESRCH)
                bt_kill_sent = true;
        }
        return;                         /* no log folding while it is leaving */
    }

    if (now >= bt_log_next_poll)
    {
        bt_log_next_poll = now + BT_LOG_POLL_MS;
        bt_read_log();
    }
    if (bt_state == M6_BT_STARTING && now - bt_started_at > BT_START_GRACE_MS)
        bt_state = M6_BT_FAILED;        /* the radio never came up */
}

enum m6_bt_state m6_bt_get(void)
{
    return bt_state;
}

const char *m6_bt_text(void)
{
    switch (bt_state)
    {
        case M6_BT_STARTING:   return "Starting Bluetooth…";
        case M6_BT_IDLE:       return "Radio ready · looking for your speaker";
        case M6_BT_CONNECTING: return "Connecting to your speaker…";
        case M6_BT_STREAMING:  return "Streaming to speaker";
        case M6_BT_FAILED:     return "Bluetooth did not start. Turn it off and on.";
        case M6_BT_OFF:
        default:               return "";
    }
}

#endif /* FIIO_M6_LINUX */
