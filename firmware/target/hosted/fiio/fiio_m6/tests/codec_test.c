/* Host: gcc -DFIIO_M6_LINUX -DAPPLICATION -I<build> -I<firmware/export> \
 * -I<firmware/target/hosted> -I<firmware/target/hosted/fiio/fiio_m6> \
 * codec_test.c ../audiohw-m6.c -o codec_test */
#include <assert.h>
#include <limits.h>
#include <string.h>
#include "audiohw.h"
#include "pcm-alsa.h"
#include "pcm_sw_volume.h"
#include "pcm_m6_mixer.h"

static int l, r, calls;
static const char *device;
void pcm_alsa_set_playback_device(const char *name) { device = name; }
void pcm_set_master_volume(int left, int right) { l=left; r=right; calls++; }
void m6_mixer_apply(const struct m6_mixer_item *items, unsigned int count)
{
    assert(count && !strcmp(items[0].name, "Master Playback Volume") &&
           !strcmp(items[0].value, "15"));
    unsigned int ch1_count = 0;
    for (unsigned int i = 0; i < count; i++)
        if (!strcmp(items[i].name, "AudioMixer CH1 Mixer En"))
        {
            assert(!strcmp(items[i].value, "On"));
            ch1_count++;
        }
    assert(ch1_count == 1);
}

int main(void)
{
    audiohw_preinit();
    assert(device && !strcmp(device, "hw:0,0") && calls == 0);
    audiohw_set_volume(-100, -200);
    assert(calls == 1 && l == -100 && r == -200);
    audiohw_postinit();
    assert(calls == 2 && l == -100 && r == -200);
    audiohw_mute(false);
    assert(l == -100 && r == -200);
    audiohw_set_volume(50, -800);
    assert(l == 0 && r == -740);
    audiohw_mute(true);
    assert(l == PCM_MUTE_LEVEL && r == PCM_MUTE_LEVEL);
    return 0;
}
