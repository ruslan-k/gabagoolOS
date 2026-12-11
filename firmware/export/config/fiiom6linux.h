/* FiiO M6: Exynos 7270, ARMv8 AArch32, Linux 3.18. */
#ifndef FIIO_M6_LINUX_CONFIG_H
#define FIIO_M6_LINUX_CONFIG_H

#define MODEL_NUMBER 125
#define MODEL_NAME "FiiO M6"
#ifndef SIMULATOR
#define CONFIG_PLATFORM PLATFORM_HOSTED
#define PIVOT_ROOT "/data/mnt/sd_0"
/* Linux owns USB/ADB; never load Rockbox mass-storage against internal eMMC. */
#define USB_NONE
#endif
#define HAVE_FPU

#define CPU_FREQ 1008000000

#define LCD_WIDTH 480
#define LCD_HEIGHT 800
#define LCD_DPI 233
#define LCD_DEPTH 16
#define LCD_PIXELFORMAT RGB565
#define CONFIG_LCD LCD_FIIO_M6
/* Hiby-style target glue: lcd-memframe copies the Rockbox buffer to ours. */
#define LCD_OPTIMIZED_UPDATE
#define LCD_OPTIMIZED_UPDATE_RECT
#define HAVE_LCD_COLOR
#define HAVE_TOUCHSCREEN
#define HAVE_BUTTON_DATA
#define HAVE_ALBUMART
#define HAVE_BMP_SCALING
#define HAVE_JPEG
#define HAVE_PNG
#define HAVE_QUICKSCREEN
#define HAVE_TAGCACHE
#define HAVE_SLOPPY_UI

#define HAVE_BACKLIGHT
#define HAVE_LCD_SHUTDOWN
#define HAVE_BACKLIGHT_BRIGHTNESS
#define MIN_BRIGHTNESS_SETTING 1
#define MAX_BRIGHTNESS_SETTING 255
#define BRIGHTNESS_STEP 5
#define DEFAULT_BRIGHTNESS_SETTING 70
#define CONFIG_BACKLIGHT_FADING BACKLIGHT_FADING_SW_SETTING
#define BACKLIGHT_FIIO_M6

#define CONFIG_RTC RTC_HOSTED
#define CODEC_SIZE 0x100000
#define PLUGIN_BUFFER_SIZE 0x100000
/* The R1 keymap has the same six controls plus a portrait touchscreen.
 * Actual evdev codes and polarity are mapped by button-m6.c. */
#define CONFIG_KEYPAD HIBY_R1_PAD
#define HAVE_VOLUME_IN_LIST
/* percent alone cannot tell a full cell from one at the shutoff point; the
 * empty-battery guard needs a voltage, and the gauge itself can give it */
#define CONFIG_BATTERY_MEASURE (PERCENTAGE_MEASURE|VOLTAGE_MEASURE)
#define CONFIG_CHARGING CHARGING_MONITOR
#define HAVE_POWEROFF_WHILE_CHARGING
#define HAVE_SW_POWEROFF
#define CONFIG_STORAGE STORAGE_HOSTFS
#define HAVE_STORAGE_FLUSH
#define HW_SAMPR_CAPS (SAMPR_CAP_44 | SAMPR_CAP_48)
#define HAVE_SW_TONE_CONTROLS
#define HAVE_SW_VOLUME_CONTROL

/* M6 uses ES9018Q2C, not the M3K's /dev/ak4376 codec. */
#define HAVE_FIIO_M6_CODEC
#ifndef SIMULATOR
/* Blank /dev/graphics/fb0 (FB_BLANK_POWERDOWN) when backlight turns off so
 * Exynos DECON releases pm_stay_awake and MIPI-DSI stops 60 Hz scanout. */
#define HAVE_LCD_ENABLE
#endif
#define BATTERY_CAPACITY_DEFAULT 1200 /* provisional; do not use as safety threshold */
#define BATTERY_CAPACITY_MIN 1200
#define BATTERY_CAPACITY_MAX 1200
#define BATTERY_CAPACITY_INC 0
#define BATTERY_DEV_NAME "battery"
#define POWER_DEV_NAME "ac"
#define BOOTFILE_EXT "m6"
#define BOOTFILE "rockbox." BOOTFILE_EXT
/* Keep Gabagool data separate from the existing Android/.rockbox state. */
#define BOOTDIR "/.gabagoolos-m6"
/* The hosted settings default is "/", which would walk the whole chroot
 * (/proc, /sys, the card) on the first scan; the music lives under $HOME. */
#define DEFAULT_TAGCACHE_SCAN_PATHS "/Music"

/* Upstream sloppy 1.5 uses the A-B repeat enum unconditionally, so the build
 * keeps AB_REPEAT_ENABLE for the enum and the classic core. The
 * decoder-accurate turn that came with the reverted port is not called (see
 * audio_codec_update_elapsed): it was reviewed NO-GO for the internal seek's
 * PCM flush and the frame lost at the loop. */
#define AB_REPEAT_ENABLE

#endif
