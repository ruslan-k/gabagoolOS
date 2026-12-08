/* nes_test.c: Rockbox's file calls, as the C library's on a temporary
 * folder (on the R1 open() reaches the card; here both are the Mac's) */
#pragma once
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <sys/types.h>
#include <unistd.h>
#define MAX_PATH 260
