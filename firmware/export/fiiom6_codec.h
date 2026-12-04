#ifndef FIIOM6_CODEC_H
#define FIIOM6_CODEC_H

/* The verified M6 boot route sets its Master ALSA control. Rockbox only
 * attenuates PCM; it never writes an unverified vendor DAC register. */
#define AUDIOHW_CAPS 0
AUDIOHW_SETTING(VOLUME, "dB", 0, 1, -74, 0, -25)
#endif

#define AUDIOHW_MUTE_ON_STOP
void audiohw_mute(int mute);
