/* SPDX-License-Identifier: GPL-3.0-only
 * FiiO M6: one bounded Classic HCI inquiry to a disposable SD snapshot.
 * Framing/query logic adapted from ruslan-k/fiio-m6-linux diag/h4-probe.c
 * at 8685eed4c960a6ec5491593f677a95dc9228a873.
 */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/vfs.h>
#include <time.h>
#include <unistd.h>

#define BT_DIR "/run/m6-sd/.gabagoolos-m6/sloppy"
#define BT_FILE "m6-bt-test.snapshot"
#define MAX_PEERS 64
struct peers { char mac[MAX_PEERS][18]; unsigned count; };

static int64_t now_ms(clockid_t clock) {
    struct timespec t;
    if (clock_gettime(clock, &t)) { perror("clock_gettime"); exit(2); }
    return (int64_t)t.tv_sec * 1000 + t.tv_nsec / 1000000;
}
static int read_event(int fd, unsigned char *buf, int64_t deadline) {
    size_t used = 0, needed = 3;
    while (used < needed) {
        int64_t rem = deadline - now_ms(CLOCK_MONOTONIC);
        if (rem <= 0) return 6;
        struct pollfd p = { .fd = fd, .events = POLLIN };
        int ready = poll(&p, 1, (int)rem);
        if (ready < 0) { if (errno == EINTR) continue; perror("poll"); return 3; }
        if (ready == 0) return 6;
        if (!(p.revents & POLLIN)) { fprintf(stderr,"H4 poll error/hangup: %x\n",p.revents); return 3; }
        ssize_t n = read(fd, buf + used, needed - used);
        if (n < 0) { if (errno == EAGAIN || errno == EINTR) continue; perror("H4 read"); return 3; }
        if (n == 0) { fputs("H4 EOF\n",stderr); return 3; }
        used += (size_t)n;
        if (used >= 3) {
            if (buf[0] != 4) { fprintf(stderr,"unexpected H4 packet type %02x\n",buf[0]); return 4; }
            needed = 3u + buf[2];
        }
    }
    return 0;
}
static int query(int fd, uint16_t opcode) {
    unsigned char cmd[4] = {1, opcode & 255, opcode >> 8, 0};
    if (write(fd, cmd, sizeof cmd) != (ssize_t)sizeof cmd) { perror("H4 query write"); return 3; }
    unsigned char b[258];
    int64_t deadline = now_ms(CLOCK_MONOTONIC) + 2000;
    for (;;) {
        int rc = read_event(fd,b,deadline);
        if (rc) return rc;
        if (b[1] != 0x0e || b[2] < 4 || (uint16_t)(b[4] | (uint16_t)b[5]<<8) != opcode) continue;
        size_t expected = opcode == 0x1001 ? 8 : 6;
        if (b[6] || (size_t)b[2]-4 != expected) return 5;
        return 0;
    }
}
/* shortcut: only Classic Inquiry Result 0x02; add 0x22/LE if observed on M6. */
static int add_result(const unsigned char *b, struct peers *list) {
    if (b[0] != 4 || b[1] != 2 || b[2] < 1) return -1;
    unsigned n = b[3];
    if (b[2] != 1u + 14u*n) return -1;
    for (unsigned i=0; i<n; i++) {
        const unsigned char *a = b + 4 + 14*i;
        char mac[18];
        snprintf(mac,sizeof mac,"%02X:%02X:%02X:%02X:%02X:%02X",a[5],a[4],a[3],a[2],a[1],a[0]);
        unsigned j=0;
        for (; j<list->count; j++) if (!strcmp(list->mac[j],mac)) break;
        if (j != list->count) continue;
        if (list->count == MAX_PEERS) return -1;
        memcpy(list->mac[list->count++],mac,sizeof mac);
    }
    return 0;
}
static int inquiry(int fd, struct peers *list) {
    const unsigned char cmd[] = {1,1,4,5,0x33,0x8b,0x9e,4,0};
    if (write(fd,cmd,sizeof cmd) != (ssize_t)sizeof cmd) { perror("H4 inquiry write"); return 3; }
    int accepted=0;
    unsigned char b[258];
    int64_t deadline=now_ms(CLOCK_MONOTONIC)+8000;
    for (;;) {
        int rc=read_event(fd,b,deadline);
        if (rc) return rc;
        if (b[1]==0x0f && b[2]==4 && b[5]==1 && b[6]==4) {
            if (b[3]) return 5;
            accepted=1;
        } else if (b[1]==2) {
            if (!accepted || add_result(b,list)) return 4;
        } else if (b[1]==1) {
            if (!accepted || b[2]!=1) return 4;
            return b[3] ? 5 : 0;
        }
    }
}
static int self_test(void) {
    struct peers p={0};
    const unsigned char truncated[]={4,2,7,1,0x2d,0x2d,0x1d,0xf4,0x3a,0x74};
    const unsigned char valid[]={4,2,15,1,0x2d,0x2d,0x1d,0xf4,0x3a,0x74,1,0,0,4,1,0x4c,0x89,0x5b};
    if (!add_result(truncated,&p) || p.count) return 1;
    if (add_result(valid,&p) || p.count!=1 || strcmp(p.mac[0],"74:3A:F4:1D:2D:2D")) return 1;
    if (add_result(valid,&p) || p.count!=1) return 1;
    puts("M6_BT_PARSER_TEST_OK malformed=rejected peer=74:3A:F4:1D:2D:2D duplicates=1");
    return 0;
}
static int publish(int dir, const struct peers *p) {
    char boot[40], tmpname[64], out[2048];
    FILE *id=fopen("/proc/sys/kernel/random/boot_id","r");
    if (!id) return 3;
    int ok=fgets(boot,sizeof boot,id) != NULL;
    if (fclose(id) || !ok || strlen(boot)!=37 || boot[36]!='\n') return 3;
    boot[36]=0;
    for (int i=0;i<36;i++) if ((i==8 || i==13 || i==18 || i==23) ? boot[i]!='-' : !((boot[i]>='0' && boot[i]<='9') || (boot[i]>='a' && boot[i]<='f'))) return 3;
    int n=snprintf(out,sizeof out,"M6BT1 %s %lld %u\n",boot,(long long)now_ms(CLOCK_BOOTTIME),p->count);
    if (n<0 || (size_t)n>=sizeof out) return 3;
    for (unsigned i=0;i<p->count;i++) {
        int m=snprintf(out+n,sizeof out-(size_t)n,"%s\n",p->mac[i]);
        if (m<0 || (size_t)m>=sizeof out-(size_t)n) return 3;
        n+=m;
    }
    snprintf(tmpname,sizeof tmpname,"%s.%ld.new",BT_FILE,(long)getpid());
    int fd=openat(dir,tmpname,O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW|O_CLOEXEC,0600);
    if (fd<0) return 3;
    size_t off=0;
    while (off<(size_t)n) {
        ssize_t w=write(fd,out+off,(size_t)n-off);
        if (w<0 && errno==EINTR) continue;
        if (w<=0) { close(fd); unlinkat(dir,tmpname,0); return 3; }
        off+=(size_t)w;
    }
    int sync_rc=fsync(fd);
    int close_rc=close(fd);
    if (sync_rc || close_rc) { unlinkat(dir,tmpname,0); return 3; }
    if (renameat(dir,tmpname,dir,BT_FILE) || fsync(dir)) { unlinkat(dir,tmpname,0); unlinkat(dir,BT_FILE,0); return 3; }
    printf("M6_BT_SNAPSHOT_OK count=%u bytes=%d\n",p->count,n);
    return 0;
}
int main(int argc, char **argv) {
    if (argc==2 && !strcmp(argv[1],"--self-test")) return self_test();
    if (argc!=1 || geteuid()!=0) return 2;
    alarm(25);
    int dir=open(BT_DIR,O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC);
    struct statfs fs;
    if (dir<0 || fstatfs(dir,&fs) || fs.f_type!=0x4d44) { perror("BT snapshot SD dir"); return 3; }
    if (unlinkat(dir,BT_FILE,0) && errno!=ENOENT) { perror("remove old BT snapshot"); return 3; }
    int fd=open("/dev/scsc_h4_0",O_RDWR|O_NONBLOCK|O_CLOEXEC);
    if (fd<0) { perror("H4 open"); return 3; }
    struct peers p={0};
    int rc=query(fd,0x1001);
    if (!rc) rc=query(fd,0x1009);
    if (!rc) rc=inquiry(fd,&p);
    if (close(fd) && !rc) { perror("H4 close"); rc=3; }
    if (!rc) rc=publish(dir,&p);
    close(dir);
    return rc;
}
