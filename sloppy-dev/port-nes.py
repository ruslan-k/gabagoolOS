#!/usr/bin/env python3
"""Copy Nofrendo, as kept in retro-go, into apps/sloppy/nes for the
Arcade's NES games, as port-opus.py copied the Opus decoder.

The source is retro-go's retro-core/components/nofrendo at one commit
(PIN). Give the folder (an unpacked copy of that commit's
retro-core/components/nofrendo) as the first argument, or none and the
script downloads that commit's archive into a fresh temporary folder and
takes the one folder out of it. Nothing in the download is run.

Kept: nofrendo.c/.h, palettes.h, config.h, nes/ (less the disassembler,
dis.c/.h) and mappers/ (less map020.c, the Famicom Disk System, and
map031.c, the NSF player: the Arcade refuses both), with COPYING and
CREDITS. Not kept: database.h, retro-go's 400 KB table of games; an
empty one stands in for it.

  --pristine   the kept files exactly as they are upstream (for a first
               commit, so the next one shows only our changes)
  (default)    the same files with our changes: each #include "x.h" made
               relative to the file (the interface builds every file with
               the same -I flags, and Rockbox has a config.h of its own),
               and the edits below, every one listed in README.gabagool
  --names      write nes_names.h from the compiled copy (cc and nm):
               every global of the core renamed nf_<name>

Run from the repository root; the copy is replaced (nes_port.h,
nes_names.h, nes_glue.c, nesemu.h and README.gabagool are ours and kept).
"""
import io, os, re, shutil, subprocess, sys, tarfile, tempfile, urllib.request

PIN = 'da12453ac4b0'
URL = 'https://codeload.github.com/ducalex/retro-go/tar.gz/' + PIN
PART = 'retro-core/components/nofrendo/'
DST = 'apps/sloppy/nes'
OURS = {'nes_port.h', 'nes_names.h', 'nes_glue.c', 'nesemu.h', 'README.gabagool'}
SKIP = {'nes/dis.c', 'nes/dis.h', 'mappers/map020.c', 'mappers/map031.c', 'database.h', 'CMakeLists.txt'}


def fetch():
    """the pinned commit's nofrendo folder, from GitHub, into a new temporary folder"""
    tmp = tempfile.mkdtemp(prefix='nofrendo-')
    data = urllib.request.urlopen(URL).read()
    with tarfile.open(fileobj=io.BytesIO(data), mode='r:gz') as t:
        for m in t.getmembers():
            name = m.name.split('/', 1)[1] if '/' in m.name else ''
            if not name.startswith(PART) or not m.isfile():
                continue
            rel = name[len(PART):]
            if '..' in rel.split('/') or rel.startswith('/'):
                continue
            out = os.path.join(tmp, rel)
            os.makedirs(os.path.dirname(out), exist_ok=True)
            with open(out, 'wb') as f:
                f.write(t.extractfile(m).read())
    return tmp


def kept(src):
    out = []
    for d in ('', 'nes', 'mappers'):
        for f in sorted(os.listdir(os.path.join(src, d) if d else src)):
            p = os.path.join(d, f) if d else f
            if os.path.isfile(os.path.join(src, p)) and p not in SKIP and (
                    p.endswith('.c') or p.endswith('.h') or p in ('COPYING', 'CREDITS')):
                out.append(p)
    return out


INC = re.compile(r'^(\s*#\s*include\s*)"([^"]+)"', re.M)


def edit(text, old, new, count=1):
    """one change, found exactly where it was: a new upstream fails loudly"""
    if text.count(old) != count:
        sys.exit('edit not found (%d times, %d wanted): %r' % (text.count(old), count, old[:60]))
    return text.replace(old, new)


DATABASE = '''/* retro-go's database.h (Mesen's game database, 400 KB) is not kept: the
 * Arcade trusts each file's own header. This empty table stands in for it,
 * so rom.c looks a game up and finds nothing. */
#pragma once

typedef struct
{
    uint32_t crc;
    uint32_t system;
    uint32_t mapper;
    uint32_t mirror;
    int prg_rom, prg_ram, chr_rom, chr_ram;
} db_game_t;

static const db_game_t games_database[] = { { 0 } };
'''


def port(files, src):
    keep = {}
    for p in files:
        keep[p] = open(os.path.join(src, p), encoding='latin-1').read()
    paths = set(files) | {'database.h'}
    for p in files:
        if not p.endswith(('.c', '.h')):
            continue
        here = os.path.dirname(p)

        def fix(m):
            name = m.group(2)
            for d in (here, ''):
                f = os.path.normpath(os.path.join(d, name))
                if f in paths:
                    return m.group(1) + '"' + os.path.relpath(f, here or '.') + '"'
            return m.group(0)
        keep[p] = INC.sub(fix, keep[p])

    k = keep
    # names first: config.h is the first thing nes.h includes
    k['config.h'] = edit(k['config.h'], '#define APP_STRING', '#include "nes_port.h"   /* GabagoolOS: names, logging, files */\n\n#define APP_STRING')
    k['nes/utils.h'] = edit(k['nes/utils.h'], '#include <stdio.h>\n#define LOG_PRINTF(level, x...) printf(x)',
                            '#include "../nes_port.h"\n#define LOG_PRINTF(level, x...) nf_log(level, x)')
    # a file shorter than its header says is refused, not read past its end
    k['nes/rom.c'] = edit(k['nes/rom.c'], '         // return NULL;\n', '         return NULL;\n')
    # the sound in integers: each channel's place in CPU cycles, and the
    # cycles a sample, in 16.16 fixed point (floats cost about 50 cycles
    # an operation on the R1, and these ran for every sample)
    k['nes/apu.h'] = edit(k['nes/apu.h'], '   float accum;\n', '   int32 accum; /* CPU cycles, 16.16 */\n', 4)
    k['nes/apu.h'] = edit(k['nes/apu.h'], '   float cycle_rate;\n', '   int32 cycle_rate; /* CPU cycles a sample, 16.16 */\n')
    a = k['nes/apu.c']
    a = edit(a, 'apu.rectangle[ch].accum += apu.rectangle[ch].freq + 1;', 'apu.rectangle[ch].accum += (apu.rectangle[ch].freq + 1) << 16;')
    a = edit(a, 'apu.triangle.accum += apu.triangle.freq;', 'apu.triangle.accum += apu.triangle.freq << 16;')
    a = edit(a, 'apu.noise.accum += apu.noise.freq;', 'apu.noise.accum += apu.noise.freq << 16;')
    a = edit(a, 'apu.dmc.accum += apu.dmc.freq;', 'apu.dmc.accum += apu.dmc.freq << 16;')
    a = edit(a, 'apu.triangle.write_latency = (int) (228 / apu.cycle_rate);',
             'apu.triangle.write_latency = (228 << 16) / apu.cycle_rate;')
    a = edit(a, 'apu.trilength_lut[i] = (int) (0.25 * i * num_samples);', 'apu.trilength_lut[i] = i * num_samples / 4;')
    a = edit(a, 'apu.cycle_rate = (float)nes->cpu_clock / apu.sample_rate;',
             'apu.cycle_rate = (int32)(((int64)nes->cpu_clock << 16) / apu.sample_rate);')
    k['nes/apu.c'] = a
    # a save state's blocks may not be longer than what they fill
    s = k['nes/state.c']
    s = edit(s, 'if (machine->cart->chr_ram_banks < (blockLength / ROM_CHR_BANK_SIZE))',
             'if (blockLength > (uint32)machine->cart->chr_ram_banks * ROM_CHR_BANK_SIZE)')
    s = edit(s, 'if (machine->cart->prg_ram_banks < ((blockLength-1) / ROM_PRG_BANK_SIZE))',
             'if (blockLength < 1 || blockLength - 1 > (uint32)machine->cart->prg_ram_banks * ROM_PRG_BANK_SIZE)')
    # two-byte reads a byte at a time: the 6502's words sit at odd
    # addresses, and a MIPS halfword load from one traps to the kernel
    s = edit(s, 'machine->cpu->pc_reg = swap16(*((uint16*)&buffer[0x5]));', 'machine->cpu->pc_reg = buffer[0x5] << 8 | buffer[0x6];')
    s = edit(s, '   uint8 buffer[600];\n\n   nes_t *machine', '   uint8 buffer[600] __attribute__((aligned(4)));\n\n   nes_t *machine')
    k['nes/state.c'] = s
    k['nes/cpu.c'] = edit(k['nes/cpu.c'], '#ifndef IS_BIG_ENDIAN\n#define PAGE_READWORD(page, addr)  (*(uint16 *)((page) + (addr)))\n#else\n'
                          '#define PAGE_READWORD(page, addr)  (page[(addr) + 1] << 8 | page[(addr)])\n#endif',
                          '#define PAGE_READWORD(page, addr)  (page[(addr) + 1] << 8 | page[(addr)])')
    # GCC's own spelling, which clang (the Mac harness) warns about
    k['nes/mem.c'] = edit(k['nes/mem.c'], '#pragma GCC diagnostic ignored "-Warray-bounds="\n',
                          '#ifndef __clang__\n#pragma GCC diagnostic ignored "-Warray-bounds="\n#endif\n')
    # nes_t is declared once (a second typedef is C11, and GabagoolOS is C99)
    k['nes/nes.h'] = edit(k['nes/nes.h'], 'typedef struct nes_s\n{', 'struct nes_s\n{')
    k['nes/nes.h'] = edit(k['nes/nes.h'], '    void (*blit_func)(uint8 *);\n} nes_t;', '    void (*blit_func)(uint8 *);\n};')
    # Namco 163's state in place, not a block kept after the game ends
    k['mappers/map019.c'] = edit(k['mappers/map019.c'], 'static void map_init(rom_t *cart)\n{\n    if (!map019)\n        map019 = malloc(sizeof(map019_t));',
                                 'static map019_t map019_mem;\n\nstatic void map_init(rom_t *cart)\n{\n    if (!map019)\n        map019 = &map019_mem;')
    # the MMC3 copies: a CHR-RAM cartridge has no CHR-ROM to copy (a NULL
    # memcpy), and a realloc that fails keeps the old block, not a NULL
    k['mappers/map004.c'] = edit(k['mappers/map004.c'],
                                 '            cart->chr_ram = realloc(cart->chr_ram, 0x2000 * cart->chr_rom_banks);\n',
                                 '            uint8 *chr_ram = realloc(cart->chr_ram, 0x2000 * cart->chr_rom_banks);\n'
                                 '            if (!chr_ram)\n            {\n'
                                 '                // Out of memory: keep the old CHR-RAM and draw from CHR-ROM\n'
                                 '                MESSAGE_WARN("map004: no memory for %d banks of CHR-RAM\\n", cart->chr_rom_banks);\n'
                                 '                return;\n            }\n'
                                 '            cart->chr_ram = chr_ram;\n')
    k['mappers/map004.c'] = edit(k['mappers/map004.c'], '        memcpy(cart->chr_ram, cart->chr_rom, 0x2000 * cart->chr_ram_banks);\n',
                                 '        if (cart->chr_rom) // A CHR-RAM cartridge has no CHR-ROM to copy\n'
                                 '            memcpy(cart->chr_ram, cart->chr_rom, 0x2000 * cart->chr_ram_banks);\n')
    # the Famicom Disk System and NSF players are not kept
    m = k['mappers/mappers.h']
    for n in ('20', '31'):
        m = edit(m, 'extern mapintf_t map%s_intf;\n' % n, '')
        m = edit(m, '    &map%s_intf,\n' % n, '')
    k['mappers/mappers.h'] = m
    k['database.h'] = DATABASE
    return keep


def names():
    """every global the compiled core defines, renamed nf_<name>"""
    tmp = tempfile.mkdtemp(prefix='nes-names-')
    open(os.path.join(DST, 'nes_names.h'), 'w').write('#pragma once\n')
    syms = set()
    srcs = [os.path.join(r, f) for r, _, fs in os.walk(DST) for f in fs if f.endswith('.c') and f != 'nes_glue.c']
    for i, c in enumerate(sorted(srcs)):
        o = os.path.join(tmp, '%d.o' % i)
        subprocess.run(['cc', '-std=gnu99', '-w', '-c', c, '-o', o], check=True)
        for line in subprocess.run(['nm', '-g', o], capture_output=True, text=True, check=True).stdout.splitlines():
            f = line.split()
            if len(f) == 3 and f[1] in 'TDBCS':
                syms.add(f[2][1:] if sys.platform == 'darwin' else f[2])
    shutil.rmtree(tmp)
    out = ['/* Every global of the NES core, renamed (made by sloppy-dev/port-nes.py --names):',
           ' * the core had a program to itself, but here mem_*, rom_*, input_* and the',
           ' * rest would meet Rockbox\'s and the Game Boy core\'s. */',
           '#pragma once']
    out += ['#define %s nf_%s' % (s, s) for s in sorted(syms) if not s.startswith('nf_')]
    open(os.path.join(DST, 'nes_names.h'), 'w').write('\n'.join(out) + '\n')
    print('%d names' % len(syms))


def main():
    args = [a for a in sys.argv[1:] if not a.startswith('--')]
    if not os.path.isdir('apps/sloppy'):
        sys.exit('run from the repository root')
    if '--names' in sys.argv:
        names()
        return
    src = args[0] if args else fetch()
    if not os.path.isfile(os.path.join(src, 'nofrendo.c')):
        sys.exit('not a nofrendo folder: ' + src)
    files = kept(src)
    keep = {p: open(os.path.join(src, p), encoding='latin-1').read() for p in files} if '--pristine' in sys.argv else port(files, src)
    if os.path.isdir(DST):
        for f in os.listdir(DST):
            if f not in OURS:
                q = os.path.join(DST, f)
                shutil.rmtree(q) if os.path.isdir(q) else os.remove(q)
    for p, text in sorted(keep.items()):
        q = os.path.join(DST, p)
        os.makedirs(os.path.dirname(q) or DST, exist_ok=True)
        open(q, 'w', encoding='latin-1').write(text)
    print('%d files, %d sources' % (len(keep), sum(p.endswith('.c') for p in keep)))
    for p in sorted(keep):
        if p.endswith('.c'):
            print('sloppy/nes/' + p)


if __name__ == '__main__':
    main()
