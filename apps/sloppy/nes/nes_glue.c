/* The NES core's front end inside GabagoolOS: what retro-go's main_nes.c
 * was to Nofrendo, cut to what the Arcade page needs. GPLv2 (the core's
 * folder is GPL v2).
 *
 * The page asks for one frame at a time from its timer and takes each
 * frame's sound for its mixer channel, as it does the Game Boy's. The
 * cartridge is read whole with Rockbox's open() (on the R1 the call that
 * reaches the card) and handed to the core, which frees it on shutdown.
 * Every block the glue allocates itself is noted here and freed in
 * nes_close(); the core frees its own (nes_shutdown). */
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "system.h"
#include "file.h"
#include "string-extra.h"                /* strlcpy */
#include "../gb/gb.h"                     /* the keys: the Arcade's pad is the Game Boy's */
#define NES_GLUE                          /* our own code: every warning */
#include "nofrendo.h"
#include "nesemu.h"

static char nes_err[96];
static bool nes_on, nes_unsup;
static int nes_hz = 44100;
static uint8_t *nes_vid;                  /* NES_PITCH x NES_H, the core draws into it */
static uint16_t *nes_pal;                 /* 256 colours */
static char nes_sav[MAX_PATH];
static int nes_sound_at, nes_sound_n;     /* the last frame's sound, in the core's buffer: taken, waiting */

/* ---- the core's messages: the first error is kept, the rest dropped ---- */
void nf_log(int level, const char *fmt, ...)
{
    if (level != 1 || nes_err[0]) return;
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(nes_err, sizeof nes_err, fmt, ap);
    va_end(ap);
    char *s = nes_err;
    while (*s == '!' || *s == ' ') s++;   /* MESSAGE_ERROR's "!! " */
    memmove(nes_err, s, strlen(s) + 1);
    size_t n = strlen(nes_err);
    if (n && nes_err[n - 1] == '\n') nes_err[n - 1] = 0;
}
static int nes_fail(const char *why)
{
    if (!nes_err[0]) strlcpy(nes_err, why, sizeof nes_err);
    return -1;
}

/* ---- the core's files, on Rockbox's calls (nes_port.h) ---- */
struct nf_file { int fd; bool out, bad; char path[MAX_PATH], tmp[MAX_PATH + 4]; };
static struct nf_file nf_files[2];        /* the core has one open at a time */
nf_file *nf_fopen(const char *path, const char *mode)
{
    struct nf_file *f = NULL;
    for (unsigned i = 0; i < sizeof nf_files / sizeof nf_files[0] && !f; i++)
        if (!nf_files[i].path[0]) f = &nf_files[i];
    if (!f || strlen(path) >= sizeof f->path) return NULL;
    f->out = mode[0] == 'w';
    f->bad = false;
    if (f->out)
    {
        /* a power cut mid-write leaves the last whole file */
        snprintf(f->tmp, sizeof f->tmp, "%s.new", path);
        f->fd = open(f->tmp, O_WRONLY | O_CREAT | O_TRUNC, 0666);
    }
    else f->fd = open(path, O_RDONLY);
    if (f->fd < 0) return NULL;
    strlcpy(f->path, path, sizeof f->path);
    return f;
}
size_t nf_fread(void *buf, size_t size, size_t n, nf_file *f)
{
    if (!f || !size) return 0;
    ssize_t got = read(f->fd, buf, size * n);
    return got > 0 ? (size_t)got / size : 0;
}
size_t nf_fwrite(const void *buf, size_t size, size_t n, nf_file *f)
{
    if (!f || !size) return 0;
    ssize_t put = write(f->fd, buf, size * n);
    if (put != (ssize_t)(size * n)) f->bad = true;
    return put > 0 ? (size_t)put / size : 0;
}
int nf_fseek(nf_file *f, long offset, int whence)
{
    return f && lseek(f->fd, offset, whence) >= 0 ? 0 : -1;
}
long nf_ftell(nf_file *f)
{
    return f ? (long)lseek(f->fd, 0, SEEK_CUR) : -1;
}
int nf_fclose(nf_file *f)
{
    if (!f) return -1;
    bool ok = !f->bad;
    if (f->out && fsync(f->fd) < 0) ok = false;
    if (close(f->fd) < 0) ok = false;
    if (f->out && (!ok || rename(f->tmp, f->path) < 0))
    {
        remove(f->tmp);
        ok = false;
    }
    f->path[0] = 0;
    return ok ? 0 : -1;
}

/* ---- a cartridge ---- */
static bool nes_magic(const uint8_t *d, size_t n, const char *m, size_t len)
{
    return n >= len && !memcmp(d, m, len);
}

/* the cartridge's own RAM, beside it as <name>.sav */
static void nes_battery_load(void)
{
    rom_t *cart = nes_getptr()->cart;
    if (!cart->battery || !cart->prg_ram) return;
    int fd = open(nes_sav, O_RDONLY);
    if (fd < 0) return;
    if (read(fd, cart->prg_ram, cart->prg_ram_banks * ROM_PRG_BANK_SIZE) < 0) {}
    close(fd);
}
int nes_battery_save(void)
{
    if (!nes_on) return -1;
    rom_t *cart = nes_getptr()->cart;
    if (!cart->battery || !cart->prg_ram || !nes_sav[0]) return -1;
    nf_file *f = nf_fopen(nes_sav, "wb");
    size_t n = cart->prg_ram_banks * ROM_PRG_BANK_SIZE;
    if (!f) return -1;
    nf_fwrite(cart->prg_ram, n, 1, f);
    return nf_fclose(f);
}

static void nes_free(void)
{
    free(nes_vid);
    free(nes_pal);
    nes_vid = NULL;
    nes_pal = NULL;
    nes_sound_n = nes_sound_at = 0;
}

/* the MMC3 copies (map004.c's map_init) put the cartridge's graphics in RAM
 * as well: what that copy takes, read from the header as rom.c reads it */
int nes_chr_copy_kb(const char *rom)
{
    static const uint8_t copies[] = { 74, 119, 176, 191, 192, 194, 195 };
    uint8_t h[16];
    int fd = open(rom, O_RDONLY);
    if (fd < 0) return 0;
    bool got = read(fd, h, sizeof h) == (ssize_t)sizeof h;
    close(fd);
    if (!got || !nes_magic(h, sizeof h, ROM_NES_MAGIC, 4)) return 0;
    int mapper = (h[7] & 0xF0) | (h[6] >> 4);
    if (h[12] | h[13] | h[14] | h[15]) mapper &= 0x0F;
    for (size_t i = 0; i < sizeof copies; i++)
        if (copies[i] == mapper) return h[5] * 8;
    return 0;
}

int nes_open(const char *rom, const char *save)
{
    nes_close();
    nes_err[0] = 0;
    nes_unsup = false;
    snprintf(nes_sav, sizeof nes_sav, "%s.sav", save);
    int fd = open(rom, O_RDONLY);
    if (fd < 0) return nes_fail("cannot read the cartridge");
    off_t size = lseek(fd, 0, SEEK_END);
    if (size < 16 || size > NES_ROM_MAX || lseek(fd, 0, SEEK_SET) != 0)
    {
        close(fd);
        return nes_fail("not a cartridge (its size)");
    }
    uint8_t *data = malloc(size);
    bool got = data && read(fd, data, size) == size;
    close(fd);
    if (!got)
    {
        free(data);
        return nes_fail(data ? "cannot read the cartridge" : "not enough memory");
    }
    /* the Famicom Disk System (it needs Nintendo's BIOS) and NSF music:
     * fine files, not ones the Arcade plays */
    if (nes_magic(data, size, ROM_FDS_MAGIC, 4) || nes_magic(data, size, ROM_FDS_RAW_MAGIC, 15) ||
        nes_magic(data, size, ROM_NSF_MAGIC, 5))
    {
        free(data);
        nes_unsup = true;
        return nes_fail("a disk or music file, not a cartridge");
    }
    if (!nes_magic(data, size, ROM_NES_MAGIC, 4))
    {
        free(data);
        return nes_fail("not an NES cartridge");
    }
    if (!nes_init(SYS_DETECT, nes_hz, true, NULL))
    {
        free(data);
        return nes_fail("not enough memory");
    }
    rom_t *cart = rom_loadmem(data, size);
    if (!cart)
    {
        free(data);
        nes_shutdown();
        return nes_fail("the cartridge is shorter than its header says");
    }
    cart->free_data_ptr = true;           /* the core's now: rom_free frees it */
    /* no game database here: a PAL game is known by its file's name, as
     * retro-go's rom_loadfile knew one */
    if (cart->system == SYS_UNKNOWN && (strstr(rom, "(E)") || strstr(rom, "(Europe)") || strstr(rom, "(A)") ||
                                        strstr(rom, "(Australia)")))
        cart->system = SYS_NES_PAL;
    int r = nes_insertcart(cart);         /* failed, it has shut the core down and freed the cartridge */
    if (r)
    {
        nes_unsup = r == -2;              /* no mapper for its chip */
        return nes_fail("cannot start the cartridge");
    }
    nes_vid = malloc(NES_PITCH * NES_H);
    nes_pal = nofrendo_buildpalette(NES_PALETTE_NOFRENDO, 16);
    if (!nes_vid || !nes_pal || !nes_getptr()->apu->buffer)
    {
        nes_shutdown();
        nes_free();
        return nes_fail("not enough memory");
    }
    memset(nes_vid, 0, NES_PITCH * NES_H);
    nes_setvidbuf(nes_vid);
    nes_battery_load();
    nes_on = true;
    return 0;
}

void nes_close(void)
{
    if (!nes_on) return;
    nes_battery_save();
    nes_on = false;
    nes_shutdown();
    nes_free();
}

bool nes_running(void) { return nes_on; }
const char *nes_error(void) { return nes_err; }
bool nes_unsupported(void) { return nes_unsup; }
const uint8_t *nes_picture(void) { return nes_vid; }
const uint16_t *nes_palette565(void) { return nes_pal; }
int nes_fps_x100(void) { return (nes_on ? nes_getptr()->refresh_rate : NES_REFRESH_RATE_NTSC) * 100; }

/* the Game Boy's keys, as the NES pad reads them */
static unsigned nes_pad(unsigned keys)
{
    static const struct { unsigned gb, nes; } map[8] = {
        { GB_RIGHT, NES_PAD_RIGHT }, { GB_LEFT, NES_PAD_LEFT }, { GB_UP, NES_PAD_UP }, { GB_DOWN, NES_PAD_DOWN },
        { GB_A, NES_PAD_A }, { GB_B, NES_PAD_B }, { GB_SELECT, NES_PAD_SELECT }, { GB_START, NES_PAD_START } };
    unsigned pad = 0;
    for (int i = 0; i < 8; i++)
        if (keys & map[i].gb) pad |= map[i].nes;
    return pad;
}
void nes_frame(unsigned keys, bool draw)
{
    if (!nes_on) return;
    input_update(0, nes_pad(keys));
    nes_emulate(draw);
    nes_sound_at = 0;
    nes_sound_n = nes_getptr()->apu->samples_per_frame;   /* apu_emulate made one frame's */
}

/* ---- sound ---- */
int nes_take_sound(int16_t *out, int max_frames)
{
    const short *b = nes_on ? nes_getptr()->apu->buffer : NULL;
    int n = nes_sound_n - nes_sound_at;
    if (!b || n <= 0) return 0;
    if (n > max_frames) n = max_frames;
    memcpy(out, b + nes_sound_at * 2, n * 2 * sizeof *out);
    nes_sound_at += n;
    return n;
}
int nes_sample_hz(void) { return nes_hz; }
/* a new rate while a game runs (a Bluetooth headset came, say): the sound
 * chip started again at it with the notes it was playing, the way a saved
 * state's sound comes back (state.c) */
void nes_set_sample_hz(int hz)
{
    if (hz < 8000 || hz == nes_hz) return;
    nes_hz = hz;
    if (!nes_on) return;
    apu_t *a = nes_getptr()->apu;
    uint8 r[0x16] = { 0 };
    for (int i = 0; i < 4; i++) { r[i] = a->rectangle[0].regs[i]; r[4 + i] = a->rectangle[1].regs[i]; }
    r[0x08] = a->triangle.regs[0]; r[0x0A] = a->triangle.regs[1]; r[0x0B] = a->triangle.regs[2];
    r[0x0C] = a->noise.regs[0]; r[0x0E] = a->noise.regs[1]; r[0x0F] = a->noise.regs[2];
    for (int i = 0; i < 4; i++) r[0x10 + i] = a->dmc.regs[i];
    r[0x15] = a->control_reg;
    const apuext_t *ext = a->ext;         /* a cartridge's own sound chip */
    apu_shutdown();
    apu_init(hz, true);
    apu_setext(ext);
    apu_reset();
    for (int i = 0; i < 0x16; i++) apu_write(0x4000 + i, r[i]);
    nes_sound_n = nes_sound_at = 0;
}

/* ---- saved states ---- */
int nes_state_save(const char *path) { return nes_on ? state_save(path) : -1; }
/* a state whose blocks all fit in the file and whose base block is whole:
 * one cut short by a power cut is refused before any of it is read in */
static bool nes_state_whole(const char *path)
{
    int fd = open(path, O_RDONLY);
    if (fd < 0) return false;
    uint8_t h[12];
    off_t size = lseek(fd, 0, SEEK_END), at = 8;
    bool ok = size >= 8 && lseek(fd, 0, SEEK_SET) == 0 && read(fd, h, 8) == 8 && !memcmp(h, "SNSS", 4), base = false;
    uint32_t blocks = ok ? (uint32_t)h[4] << 24 | h[5] << 16 | h[6] << 8 | h[7] : 0;
    for (uint32_t k = 0; ok && k < blocks; k++)
    {
        ok = lseek(fd, at, SEEK_SET) == at && read(fd, h, 12) == 12;
        uint32_t len = (uint32_t)h[8] << 24 | h[9] << 16 | h[10] << 8 | h[11];
        ok = ok && len <= (uint32_t)(size - at - 12);
        if (ok && !memcmp(h, "BASR", 4)) base = len >= 0x1931;
        at += 12 + (off_t)len;
    }
    close(fd);
    return ok && base;
}
int nes_state_load(const char *path)
{
    if (!nes_on || !nes_state_whole(path)) return -1;
    if (state_load(path) < 0)
    {
        /* read halfway (the card failed under it): start the game again */
        nes_reset(false);
        nes_setvidbuf(nes_vid);
        return -1;
    }
    return 0;
}
