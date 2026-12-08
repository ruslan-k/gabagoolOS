/* What the NES core (Nofrendo, by way of retro-go) reaches outside itself
 * inside GabagoolOS. GPLv2.
 *
 * Included first, from config.h: the core's globals renamed out of the
 * way, its messages to the glue, and its files through Rockbox's file
 * calls. On the R1 the C library's fopen opens Linux's own /, not the card;
 * Rockbox's open() is the call that reaches the card. nes_glue.c has the
 * other side of each. */
#pragma once
#include <stdio.h>
#include <stddef.h>
#include "nes_names.h"

#ifndef NES_GLUE
/* the core as upstream wrote it: its unused parameters, () prototypes and
 * the like are left as they are, and not warned about in every build */
#pragma GCC diagnostic ignored "-Wunused-parameter"
#pragma GCC diagnostic ignored "-Wstrict-prototypes"
#pragma GCC diagnostic ignored "-Wsign-compare"
#pragma GCC diagnostic ignored "-Wimplicit-fallthrough"
#endif

void nf_log(int level, const char *fmt, ...);   /* 1: an error, kept for nes_error(); the rest dropped */

/* stdio's file calls, the few the core makes (saved states). Files written
 * go to <path>.new and are renamed over <path> when closed whole. */
typedef struct nf_file nf_file;
nf_file *nf_fopen(const char *path, const char *mode);
size_t nf_fread(void *buf, size_t size, size_t n, nf_file *f);
size_t nf_fwrite(const void *buf, size_t size, size_t n, nf_file *f);
int nf_fseek(nf_file *f, long offset, int whence);
long nf_ftell(nf_file *f);
int nf_fclose(nf_file *f);
#define FILE nf_file
#define fopen nf_fopen
#define fread nf_fread
#define fwrite nf_fwrite
#define fseek nf_fseek
#define ftell nf_ftell
#define fclose nf_fclose
