/* M6 ALSA route is initialized here; keep volume digital.
 * The verified hw:0,0 path accepts 16-bit stereo PCM on this device. */
#include "config.h"
#include "audiohw.h"
#include "pcm-alsa.h"
#include "pcm_sw_volume.h"
#include "pcm_m6_mixer.h"
#include "sound.h"

static int left = -250, right = -250;   /* below the M6 minimum: silent until set */
static bool muted = false;

/* The bottom of this target's range is a real mute, like ibasso/jz4740:
 * pcm_sw_volume treats PCM_MUTE_LEVEL as silence and any larger value as a
 * level.  The minimum is -74 dB on the M6, not -740 (that is the ibasso
 * 0.1 dB scale); comparing against the setting's own minimum keeps this
 * true if the codec range ever changes. */
static int sw_vol(int v) { return v <= sound_min(SOUND_VOLUME) ? PCM_MUTE_LEVEL : v; }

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
    pcm_set_master_volume(sw_vol(left), sw_vol(right));
    m6_mixer_apply(stock_route, sizeof stock_route / sizeof stock_route[0]);
}

void audiohw_close(void) { }
void audiohw_set_frequency(int fsel) { (void)fsel; }

void audiohw_set_volume(int l, int r)
{
    int mn = sound_min(SOUND_VOLUME), mx = sound_max(SOUND_VOLUME);
    left = l < mn ? mn : l > mx ? mx : l;
    right = r < mn ? mn : r > mx ? mx : r;
    if (!muted)
        pcm_set_master_volume(sw_vol(left), sw_vol(right));
}

void audiohw_mute(int on)
{
    muted = !!on;
    if (muted)
        pcm_set_master_volume(PCM_MUTE_LEVEL, PCM_MUTE_LEVEL);
    else
        pcm_set_master_volume(sw_vol(left), sw_vol(right));
}
