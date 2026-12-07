/***************************************************************************
 *             __________               __   ___.
 *   Open      \______   \ ____   ____ |  | _\_ |__   _______  ___
 *   Source     |       _//  _ \_/ ___\|  |/ /| __ \ /  _ \  \/  /
 *   Jukebox    |    |   (  <_> )  \___|    < | \_\ (  <_> > <  <
 *   Firmware   |____|_  /\____/ \___  >__|_ \|___  /\____/__/\_ \
 *                     \/            \/     \/    \/            \/
 * $Id$
 *
 * Copyright (C) 2005 Dave Chapman
 *
 * This program is free software; you can redistribute it and/or
 * modify it under the terms of the GNU General Public License
 * as published by the Free Software Foundation; either version 2
 * of the License, or (at your option) any later version.
 *
 * This software is distributed on an "AS IS" basis, WITHOUT WARRANTY OF ANY
 * KIND, either express or implied.
 *
 ****************************************************************************/
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <ctype.h>
#include <inttypes.h>
#include <errno.h>
#ifndef EINTR
#define EINTR 4
#endif
#include "platform.h"

#include "metadata.h"
#include "metadata_common.h"
#include "metadata_parsers.h"


#include "logf.h"

//NOTE: buf size must be >= 92 bytes
int get_ogg_format_and_move_to_comments(int fd, unsigned char *buf)
{
    /* 92 bytes is enough for both Vorbis and Speex headers */
    if ((lseek(fd, 0, SEEK_SET) < 0) || (read(fd, buf, 92) < 92))
    {
        return AFMT_UNKNOWN;
    }

    /* All Ogg streams start with OggS */
    if (memcmp(buf, "OggS", 4) != 0)
    {
        return AFMT_UNKNOWN;
    }

    /* Check for format magic and then get metadata */
    if (memcmp(&buf[29], "vorbis", 6) == 0)
    {
        /* Comments are in second Ogg page (byte 58 onwards for Vorbis) */
        if (lseek(fd, 58, SEEK_SET) < 0)
        {
            return AFMT_UNKNOWN;
        }
        return AFMT_OGG_VORBIS;
    }
    else if (memcmp(&buf[28], "Speex   ", 8) == 0)
    {
        uint32_t header_size = get_long_le(&buf[60]);

        /* Comments are in second Ogg page (byte 108 onwards for Speex) */
        if (lseek(fd, 28 + header_size, SEEK_SET) < 0)
        {
            return AFMT_UNKNOWN;
        }

        return AFMT_SPEEX;
    }
    else if (memcmp(&buf[28], "OpusHead", 8) == 0)
    {
        /* Comments are in second Ogg page (byte 108 onwards for Speex) */
        if (lseek(fd, 47, SEEK_SET) < 0)
        {
            DEBUGF("Could not seek to ogg");
            return AFMT_UNKNOWN;
        }
        return AFMT_OPUS;
    }
    /* Unsupported format, try to print the marker, catches Ogg/FLAC at least */
    DEBUGF("Unsupported format in Ogg stream: %16s\n", &buf[28]);
    return AFMT_UNKNOWN;
}

/* Validate a page header found by the tail scan: complete 27-byte header,
 * stream_structure_version 0, a non-empty segment table inside the read.
 * With require_eof the page must also end exactly at filesize, i.e. it is
 * really the last page. Returns false for audio payload that merely contains
 * the letters "OggS". */
#define OGG_TAIL_MAX_HITS 64

static bool ogg_page_is_last(int fd, off_t pos, off_t filesize, bool require_eof)
{
    unsigned char hdr[27 + 255];
    long r;
    off_t body = 0;
    int nsegs;
    int k;

    if (pos < 0 || pos + 27 > filesize)
        return false;

    do
    {
        if (lseek(fd, pos, SEEK_SET) < 0)
            return false;
        r = read(fd, hdr, sizeof(hdr));
    }
    while (r < 0 && errno == EINTR);

    if (r < 27 || memcmp(hdr, "OggS", 4) != 0 || hdr[4] != 0)
        return false;

    nsegs = hdr[26];
    if (nsegs <= 0 || r < 27 + nsegs)
        return false;

    for (k = 0; k < nsegs; k++)
        body += hdr[27 + k];

    if (require_eof && pos + 27 + nsegs + body != filesize)
        return false;

    return true;
}

/* A simple parser to read vital metadata from an Ogg Vorbis file. 
 * Can also handle parsing Ogg Speex files for metadata. Returns
 * false if metadata needed by the codec couldn't be read.
 */
bool get_ogg_metadata(int fd, struct mp3entry* id3)
{

    /* An Ogg File is split into pages, each starting with the string 
     * "OggS". Each page has a timestamp (in PCM samples) referred to as
     * the "granule position".
     *
     * An Ogg Vorbis has the following structure:
     * 1) Identification header (containing samplerate, numchannels, etc)
     * 2) Comment header - containing the Vorbis Comments
     * 3) Setup header - containing codec setup information
     * 4) Many audio packets...
     *
     * An Ogg Speex has the following structure:
     * 1) Identification header (containing samplerate, numchannels, etc)
     *    Described in this page: (http://www.speex.org/manual2/node7.html)
     * 2) Comment header - containing the Vorbis Comments
     * 3) Many audio packets.
     */

    /* Use the path name of the id3 structure as a temporary buffer. */
    unsigned char* buf = (unsigned char *)id3->path;
    long comment_size;
    long last_serial = 0;
    long serial, r;
    int i;

    id3->codectype = get_ogg_format_and_move_to_comments(fd, buf);

    switch (id3->codectype)
    {
        case AFMT_OGG_VORBIS:
            id3->frequency = get_long_le(&buf[40]);
            id3->vbr = true;
            break;
        case AFMT_SPEEX:
            id3->frequency = get_slong(&buf[64]);
            id3->vbr = get_long_le(&buf[88]);
            break;
        case AFMT_OPUS:
            id3->frequency = 48000;
            id3->vbr = true;
            // FIXME handle an actual channel mapping table
            break;
        default:
            return false;
    }

    id3->filesize = filesize(fd);
    
    /* We need to ensure the serial number from this page is the same as the
     * one from the last page (since we only support a single bitstream).
     */
    serial = get_long_le(&buf[14]);
    long remaining = 0;
    comment_size = read_vorbis_tags(fd, id3, remaining);

    /* We now need to search for the last page in the file - identified by 
     * by ('O','g','g','S',0) and retrieve totalsamples.
     */

    /* A page is always < 64 kB, but id3->path is only MAX_PATH bytes, so the
     * tail is walked in windows and every "OggS" offset in it is remembered.
     * Reading the tail into that buffer in one go ended after a single
     * window and lost the last page, which made every Ogg fail the serial
     * check below (found on the M6: 93 kB file, header 4 kB before the end).
     * The offsets are validated afterwards: payload bytes can look like a
     * page header, and the old code believed the last hit unconditionally. */
    off_t filesize = (off_t)id3->filesize;
    off_t tail_start = filesize - MIN((off_t)(64 * 1024), filesize);
    off_t found = -1;
    off_t found_at[OGG_TAIL_MAX_HITS];
    int nfound = 0;
    int carry = 0;
    int k;

    if (tail_start < 0)
        return false;

    if (lseek(fd, tail_start, SEEK_SET) < 0)
        return false;

    while (tail_start < filesize)
    {
        int want = (int)MIN((off_t)((int)sizeof(id3->path) - carry),
                            filesize - tail_start);
        do
            r = read(fd, &buf[carry], want);
        while (r < 0 && errno == EINTR);
        if (r <= 0)
            break;

        int have = carry + r;
        for (i = 0; i + 3 < have; i++)
        {
            if (buf[i] == 'O' && memcmp(&buf[i], "OggS", 4) == 0)
            {
                if (nfound == OGG_TAIL_MAX_HITS)
                {
                    memmove(found_at, &found_at[1],
                            (OGG_TAIL_MAX_HITS - 1) * sizeof(found_at[0]));
                    nfound--;
                }
                found_at[nfound++] = tail_start - carry + i;
            }
        }

        carry = have < 3 ? have : 3;
        memmove(buf, &buf[have - carry], carry);
        tail_start += r;
    }

    /* Newest page that ends exactly at EOF; if a file has trailing data after
     * its last page, fall back to the newest structurally valid page. */
    for (k = nfound - 1; k >= 0 && found < 0; k--)
        if (ogg_page_is_last(fd, found_at[k], filesize, true))
            found = found_at[k];
    for (k = nfound - 1; k >= 0 && found < 0; k--)
        if (ogg_page_is_last(fd, found_at[k], filesize, false))
            found = found_at[k];

    if (found < 0 || lseek(fd, found, SEEK_SET) < 0)
        return false;

    do
        r = read(fd, buf, 27);
    while (r < 0 && errno == EINTR);

    if (r < 27)
        return false;

    id3->samples = get_long_le(&buf[6]);
    last_serial = get_long_le(&buf[14]);

    /* This file has mutiple vorbis bitstreams (or is corrupt). */
    /* FIXME we should display an error here. */
    if (serial != last_serial)
    {
        logf("serialno mismatch");
        logf("%ld", serial);
        logf("%ld", last_serial);
        return false;
    }

    id3->length = ((int64_t) id3->samples * 1000) / id3->frequency;
    if (id3->length <= 0)
    {
        logf("ogg length invalid!");
        return false;
    }
    
    id3->bitrate = (((int64_t) id3->filesize - comment_size) * 8) / id3->length;
    
    return true;
}

