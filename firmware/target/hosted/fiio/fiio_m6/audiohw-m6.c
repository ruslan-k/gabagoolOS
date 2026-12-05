/* M6 ALSA route is initialized here; keep volume digital.
 * The verified hw:0,0 path accepts 16-bit stereo PCM on this device. */
#include "config.h"
#include "audiohw.h"
#include "pcm-alsa.h"
#include "pcm_sw_volume.h"
#include "pcm_m6_mixer.h"

static int left = -250, right = -250;
static bool muted = false;

void audiohw_preinit(void)
{
    pcm_alsa_set_playback_device("hw:0,0");
}

/* CH1 gate was isolated by an audible native A/B; remaining stock controls
 * were observed across Android idle/playback but are not individually proven. */
static const struct m6_mixer_item stock_route[] = {
    { "Master Playback Volume", "15" }, /* ES9018: 0 = loud, 255 = mute */
    { "AudioMixer CH1 Mixer En", "On" }, /* Ear-confirmed native A/B: opens headphone path. */
    { "AudioMixer CH1 XFS",    "64fs" },
    { "bypass IIR",            "Off" },
    { "Bypass FIR",            "Off" },
    { "DAC_AMP_POWER_TEST",    "On" },
    { "Playback Left mute",    "Off" },
    { "Playback Right mute",   "Off" },
};

void audiohw_postinit(void)
{
    /* The ALSA mutex is ready only after preinit. audio_thread enters with
     * pcm_mute asserted, so a muted start here would stay silent forever. */
    pcm_set_master_volume(left, right);
    m6_mixer_apply(stock_route, sizeof stock_route / sizeof stock_route[0]);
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
