/* Host: gcc -DFIIO_M6_LINUX -DAPPLICATION -I<build> -I<firmware/export> \
 * -I<firmware/target/hosted> -I<firmware/target/hosted/fiio/fiio_m6> \
 * codec_test.c ../audiohw-m6.c -o codec_test */
#include <assert.h>
#include <limits.h>
#include <string.h>
#include "audiohw.h"
#include "pcm-alsa.h"
#include "pcm_sw_volume.h"

static int l, r, calls;
static const char *device;
void pcm_alsa_set_playback_device(const char *name) { device = name; }
void pcm_set_master_volume(int left, int right) { l=left; r=right; calls++; }

int main(void)
{
    audiohw_preinit();
    assert(device && !strcmp(device, "hw:0,0") && calls == 0);
    audiohw_set_volume(-100, -200);
    assert(calls == 0);
    audiohw_postinit();
    assert(calls == 2 && l == PCM_MUTE_LEVEL && r == PCM_MUTE_LEVEL);
    audiohw_mute(false);
    assert(l == -100 && r == -200);
    audiohw_set_volume(50, -800);
    assert(l == 0 && r == -740);
    audiohw_mute(true);
    assert(l == PCM_MUTE_LEVEL && r == PCM_MUTE_LEVEL);
    return 0;
}
