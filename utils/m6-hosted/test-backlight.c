/* Host regression: the capless M6 player must use preopened backlight fds. */
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include "../../firmware/target/hosted/backlight-unix.c"
#define CHECK(condition) do { if (!(condition)) { \
    fprintf(stderr, "check failed: %s at line %d\n", #condition, __LINE__); exit(1); \
} } while (0)

bool sysfs_set_int(const char *path, int value)
{
    (void)path; (void)value;
    errno = EACCES; /* Opening system-owned sysfs after cap drop fails. */
    return false;
}

static void expect(int fd, const char *value)
{
    char buf[16] = {0};
    CHECK(lseek(fd, 0, SEEK_SET) == 0);
    CHECK(read(fd, buf, sizeof(buf) - 1) >= 0);
    CHECK(strcmp(buf, value) == 0);
}

static int scratch_fd(void)
{
    char path[512];
    const char *dir = getenv("TMPDIR");
    CHECK(dir && snprintf(path, sizeof path, "%s/m6-backlight-XXXXXX", dir) < (int)sizeof path);
    int fd = mkstemp(path);
    CHECK(fd >= 0 && unlink(path) == 0);
    return fd;
}

int main(void)
{
    int brightness = scratch_fd(), power = scratch_fd();
    CHECK(dup2(brightness, 70) == 70);
    CHECK(dup2(power, 71) == 71);
    CHECK(backlight_hw_init());
    expect(70, "70");
    expect(71, "0");
    backlight_hw_off();
    expect(71, "4");
    backlight_hw_on();
    expect(71, "0");
    backlight_hw_brightness(35);
    expect(70, "35");
    puts("M6_BACKLIGHT_FD_OK");
    return 0;
}
