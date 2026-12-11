/* The NES core as the Arcade page sees it. GPLv2.
 * One cartridge at a time; every call from the UI thread. The keys are the
 * Game Boy core's (gb/gb.h): the same pad on the screen plays both. */
#ifndef SLOPPY_NESEMU_H
#define SLOPPY_NESEMU_H
#include <stdbool.h>
#include <stdint.h>

/* the picture: 256 x 240 colour numbers, a row NES_PITCH apart, the first
 * pixel NES_LEFT in; a TV hid 8 lines and columns at each edge, so the
 * Arcade shows the 240 x 224 inside them */
#define NES_W 256
#define NES_H 240
#define NES_PITCH 272
#define NES_LEFT 8
#define NES_CUT 8
#define NES_SHOW_W (NES_W - 2 * NES_CUT)        /* 240 */
#define NES_SHOW_H (NES_H - 2 * NES_CUT)        /* 224 */
#define NES_ROM_MAX (2 * 1024 * 1024)           /* the largest cartridge read */

/* rom: the cartridge (.nes); save: its battery save's path less ".sav".
 * 0 when it runs, else -1 and nes_error() says why; nes_unsupported() is
 * true when the file is fine but needs a chip the core doesn't have (or is
 * a Famicom Disk System or NSF file). */
int nes_open(const char *rom, const char *save);
void nes_close(void);                           /* writes the battery save, frees it all */
bool nes_running(void);
const char *nes_error(void);
bool nes_unsupported(void);
/* KB a cartridge needs beyond its file and the core: its graphics, copied to
 * RAM for a chip that writes them (the MMC3 copies); 0 for the rest */
int nes_chr_copy_kb(const char *rom);

/* one frame with these keys held (GB_RIGHT .. GB_START); draw: make its
 * picture (a frame skipped to catch up need not) */
void nes_frame(unsigned keys, bool draw);
const uint8_t *nes_picture(void);               /* NES_PITCH x NES_H colour numbers */
const uint16_t *nes_palette565(void);           /* 256 colours, RGB565 */
/* the sound of the frames since the last call, stereo, at nes_sample_hz();
 * taken, it is gone (one frame's is kept, the Arcade takes it every frame) */
int nes_take_sound(int16_t *out, int max_frames);
int nes_sample_hz(void);
void nes_set_sample_hz(int hz);                 /* before nes_open, or while a game runs */
int nes_fps_x100(void);                         /* 6000, or 5000 for a PAL game */

int nes_state_save(const char *path);           /* 0 when written */
int nes_state_load(const char *path);           /* 0 when read; a bad file leaves the game as it was */
int nes_battery_save(void);                     /* the cartridge's own save, now */

#endif
