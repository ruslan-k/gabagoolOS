/* Nominal-value ALSA control writes for the M6.
 *
 * The stock Android stack flips a handful of controls right before it starts
 * sounding; this applies the same values by name. Enum names are resolved
 * through the control list, because this kernel rejects INFO lookups that only
 * carry a name. */
#ifndef PCM_M6_MIXER_H
#define PCM_M6_MIXER_H

struct m6_mixer_item
{
    const char *name;
    const char *value;   /* enum name, boolean On/Off, or integer value */
};

void m6_mixer_apply(const struct m6_mixer_item *items, unsigned int count);

#endif
