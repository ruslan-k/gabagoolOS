#define _GNU_SOURCE
#include <assert.h>
#include <errno.h>
#include <grp.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/prctl.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>
#include <linux/capability.h>
#include "../m6_bt_snapshot.h"
static const char *uuid="4a10b21b-b7f2-4dbb-be9b-66138a973031";
static char text[2049];
static void fixture(const char *boot, int64_t stamp, unsigned count) {
    int n=snprintf(text,sizeof text,"M6BT1 %s %lld %u\n",boot,(long long)stamp,count);
    assert(n>0 && (size_t)n<sizeof text);
    for (unsigned i=0;i<count;i++) {
        int r=snprintf(text+n,sizeof text-(size_t)n,"00:00:00:00:00:%02X\n",i);
        assert(r==18 && (size_t)r<sizeof text-(size_t)n);
        n+=r;
    }
}
static void expect(enum m6_bt_read_result wanted, int64_t now) {
    struct m6_bt_peers p;
    memset(&p,0xA5,sizeof p);
    enum m6_bt_read_result got=m6_bt_parse(text,strlen(text),uuid,now,&p);
    if (got!=wanted) { fprintf(stderr,"wanted=%d got=%d text=%s\n",wanted,got,text); exit(1); }
    if (got!=M6_BT_OK) assert(p.count==0);
}
static int unit(void) {
    struct m6_bt_peers p;
    for (unsigned count=0;count<=64;count++) {
        fixture(uuid,100000,count);
        assert(m6_bt_parse(text,strlen(text),uuid,100000,&p)==M6_BT_OK);
        assert(p.count==count);
    }
    fixture(uuid,100000,2);
    expect(M6_BT_OK,159000);
    expect(M6_BT_OK,160000);
    expect(M6_BT_STALE,160001);
    expect(M6_BT_STALE,99999);
    fixture("00000000-0000-0000-0000-000000000000",100000,2);
    expect(M6_BT_FOREIGN_BOOT,100000);
    fixture(uuid,100000,2); text[strlen(text)-1]=0; expect(M6_BT_MALFORMED,100000);
    fixture(uuid,100000,2); strcat(text,"x"); expect(M6_BT_MALFORMED,100000);
    fixture(uuid,100000,2); memcpy(strstr(text,"00:00:00:00:00:01"),"00:00:00:00:00:00",17); expect(M6_BT_MALFORMED,100000);
    fixture(uuid,100000,2); text[strlen(text)-2]='a'; expect(M6_BT_MALFORMED,100000);
    fixture(uuid,100000,65); expect(M6_BT_MALFORMED,100000);
    fixture(uuid,100000,2); text[6]='Z'; expect(M6_BT_MALFORMED,100000);
    fixture(uuid,100000,2); text[43]='-'; expect(M6_BT_MALFORMED,100000);
    struct m6_bt_peers missing;
    assert(m6_bt_read("/this-file-does-not-exist/m6-bt",&missing)==M6_BT_MISSING && missing.count==0);
    puts("M6_BT_READER_UNIT_OK counts=0..64 ttl=59,60/61,future foreign malformed dup oversize missing");
    return 0;
}
static int live(int argc, char **argv) {
    if (argc==3 && !strcmp(argv[1],"--chroot-player")) {
        char *end; long pid=strtol(argv[2],&end,10);
        if (*end || pid<2 || pid>32768) return 2;
        char path[64]; snprintf(path,sizeof path,"/proc/%ld/root",pid);
        if (chroot(path) || chdir("/") || setgroups(0,NULL) ||
            setresgid(1023,1023,1023) || setresuid(1023,1023,1023) ||
            prctl(PR_SET_NO_NEW_PRIVS,1,0,0,0)) { perror("sandbox drop"); return 2; }
        struct __user_cap_header_struct h={.version=_LINUX_CAPABILITY_VERSION_3};
        struct __user_cap_data_struct caps[2]={{0},{0}};
        if (syscall(SYS_capget,&h,caps) || caps[0].effective || caps[1].effective) return 2;
        printf("READER_CREDS uid=%d gid=%d capeff=0\n",geteuid(),getegid());
    } else if (argc!=2 || strcmp(argv[1],"--live")) return 2;
    struct m6_bt_peers p;
    enum m6_bt_read_result r=m6_bt_read(M6_BT_SNAPSHOT_PATH,&p);
    printf("READER_RESULT=%d COUNT=%u\n",r,p.count);
    for (unsigned i=0;i<p.count;i++) printf("MAC=%s\n",p.mac[i]);
    return r==M6_BT_OK ? 0 : 1;
}
int main(int argc, char **argv) { return argc==1 ? unit() : live(argc,argv); }
