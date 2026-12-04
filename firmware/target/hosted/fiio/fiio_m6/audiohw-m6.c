/* M6 ALSA hardware route belongs to the boot script; keep volume digital.
 * The verified hw:0,0 path accepts 16-bit stereo PCM on this device. */
#include "config.h"
#include "audiohw.h"
#include "pcm-alsa.h"
#include "pcm_sw_volume.h"

static int left = -250, right = -250;
static bool muted = true;

void audiohw_preinit(void)
{
    pcm_alsa_set_playback_device("hw:0,0");
}

void audiohw_postinit(void)
{
    /* The ALSA mutex is ready only after preinit; arm a safe initial gain. */
    pcm_set_master_volume(left, right);
    if (muted)
        pcm_set_master_volume(PCM_MUTE_LEVEL, PCM_MUTE_LEVEL);
}

void audiohw_close(void) { }
void audiohw_set_frequency(int fsel) { (void)fsel; }

void audiohw_set_volume(int l, int r)
{
    left = l < -740 ? -740 : l > 0 ? 0 : l;
    right = r < -740 ? -740 : r > 0 ? 0 : r;
    if (!muted)
        pcm_set_master_volume(left, right);
}

void audiohw_mute(int on)
{
    muted = !!on;
    if (muted)
        pcm_set_master_volume(PCM_MUTE_LEVEL, PCM_MUTE_LEVEL);
    else
        pcm_set_master_volume(left, right);
}
