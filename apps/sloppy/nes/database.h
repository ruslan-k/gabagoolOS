/* retro-go's database.h (Mesen's game database, 400 KB) is not kept: the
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
