/* M6 ALSA route is initialized here; keep volume digital.
 * The verified hw:0,0 path accepts 16-bit stereo PCM on this device. */
#include "config.h"
#include "audiohw.h"
#include "pcm-alsa.h"
#include "pcm_sw_volume.h"
#include "pcm_m6_mixer.h"
#include "sound.h"

/* audiohw_set_volume() is called with centibels: sound_set_volume()
 * multiplies the setting's whole dB by 10 before it gets here.  The M6
 * codec metadata is -74..0 dB, so the bottom is -740 cb.  pcm_sw_volume
 * treats PCM_MUTE_LEVEL as silence; without the comparison 0 % would play
 * at -74 dB. */
static int left = PCM_MUTE_LEVEL, right = PCM_MUTE_LEVEL;
static bool muted = false;

static int sw_vol(int cb)
{
    return cb <= sound_min(SOUND_VOLUME) * 10 ? PCM_MUTE_LEVEL : cb;
}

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
    /* No level cached yet: start silent.  sound_settings_apply() and the
     * PCM start path set the real level and unmute. */
    pcm_set_master_volume(muted ? PCM_MUTE_LEVEL : sw_vol(left),
                          muted ? PCM_MUTE_LEVEL : sw_vol(right));
    m6_mixer_apply(stock_route, sizeof stock_route / sizeof stock_route[0]);
}

void audiohw_close(void) { }
void audiohw_set_frequency(int fsel) { (void)fsel; }

void audiohw_set_volume(int l, int r)
{
    int mn = sound_min(SOUND_VOLUME) * 10, mx = sound_max(SOUND_VOLUME) * 10;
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
