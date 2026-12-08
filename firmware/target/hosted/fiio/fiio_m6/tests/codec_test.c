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
#include "sound.h"

static int l, r, calls;
static const char *device;
int sound_min(int setting) { assert(setting == SOUND_VOLUME); return -74; }
int sound_max(int setting) { assert(setting == SOUND_VOLUME); return 0; }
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
    audiohw_set_volume(-30, -35);
    assert(calls == 1 && l == -30 && r == -35);
    audiohw_postinit();
    assert(calls == 2 && l == -30 && r == -35);
    audiohw_mute(false);
    assert(l == -30 && r == -35);
    audiohw_set_volume(-30, -800);
    assert(l == -30 && r == PCM_MUTE_LEVEL);   /* below -74 clamps to the mute bottom */
    /* the bottom of the range is silence: 0 % must not play at -74 dB.  The
     * stored level stays -74 so unmute restores the clamped value. */
    audiohw_mute(false);
    assert(l == -30 && r == PCM_MUTE_LEVEL);
    audiohw_set_volume(-73, -73);
    assert(l == -73 && r == -73);
    audiohw_set_volume(-74, -73);
    assert(l == PCM_MUTE_LEVEL && r == -73);
    audiohw_set_volume(-75, -73);
    assert(l == PCM_MUTE_LEVEL && r == -73);
    audiohw_mute(true);
    assert(l == PCM_MUTE_LEVEL && r == PCM_MUTE_LEVEL);
    audiohw_mute(false);
    assert(l == PCM_MUTE_LEVEL && r == -73);   /* restores the clamped level */
    audiohw_set_volume(-73, -73);
    audiohw_mute(true);
    audiohw_mute(false);
    assert(l == -73 && r == -73);
    audiohw_set_volume(50, 1);
    assert(l == 0 && r == 0);                  /* above 0 clamps to the ceiling */
    return 0;
}
