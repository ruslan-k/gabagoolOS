/* Album shuffle's layout (sloppy_albumshuf.h) on made-up lists, and a copy
 * of playlist_reorder()'s index walk (apps/playlist.c) on a model of
 * Rockbox's playlist indices. Run by run-album-shuffle-test.sh. */
#include <assert.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "../sloppy_albumshuf.h"

#define MAXN 6000
struct song { int album, disc, num, id; const char *path; bool lib; };
static struct song songs[MAXN];
static char paths[MAXN][64];
static unsigned rnd_state = 12345;
static unsigned rnd(void) { rnd_state = rnd_state * 1103515245u + 12345u; return rnd_state >> 8; }

/* a library of na albums, some with two discs, some songs with no track
 * number, one song in twice; the last albums as folders only */
static int make(int na, int folders)
{
    int n = 0;
    for (int a = 0; a < na && n < MAXN - 40; a++)
    {
        int tracks = 1 + (int)(rnd() % 14), discs = a % 5 == 0 ? 2 : 1;
        bool lib = a < na - folders;
        for (int d = 1; d <= discs; d++)
            for (int k = 1; k <= tracks; k++, n++)
            {
                struct song *s = &songs[n];
                s->album = a; s->disc = d; s->num = (a % 7 == 3 && k == 2) ? 0 : k; s->id = n; s->lib = lib;
                if (discs > 1) snprintf(paths[n], sizeof paths[n], "/Music/Folder %d/%d-%02d song.flac", a, d, k);
                else snprintf(paths[n], sizeof paths[n], "/Music/Folder %d/%02d song.flac", a, k);
                s->path = paths[n];
            }
    }
    songs[n] = songs[n / 2]; n++;   /* a song twice in the list */
    return n;
}
static void keys(struct sl_as *e, const int *list, int n)
{
    for (int i = 0; i < n; i++)
    {
        const struct song *s = &songs[list[i]];
        if (s->lib) sl_as_key_song(&e[i], s->album, s->disc, s->num, s->id, i);
        else sl_as_key_path(&e[i], s->path, i);
    }
}
static int sub_of(const struct song *s)
{
    if (s->lib) return (s->disc > 0 ? s->disc : 1) << 16 | s->num;
    struct sl_as e; sl_as_key_path(&e, s->path, 0); return (int)e.sub;
}

/* the layout of list (n songs, the one at cur playing) with seed: songs in play order */
static int lay(const int *list, int n, unsigned seed, int cur, int *out)
{
    struct sl_as *e = malloc(sizeof *e * (size_t)n);
    int *order = malloc(sizeof *order * (size_t)n);
    keys(e, list, n);
    assert(sl_as_groups(e, n));
    int first = sl_as_layout(e, n, seed, cur, order);
    for (int k = 0; k < n; k++) out[k] = list[order[k]];
    /* a permutation */
    char *seen = calloc((size_t)n, 1);
    for (int k = 0; k < n; k++) { assert(order[k] >= 0 && order[k] < n && !seen[order[k]]); seen[order[k]] = 1; }
    free(seen); free(order); free(e);
    return first;
}

/* ---- playlist_reorder()'s walk, as in apps/playlist.c, on indices with
 * the index, first_index and seek search Rockbox keeps */
struct pl { unsigned long *indices; int amount, index, first_index; };
static void reorder(struct pl *p, int *order, int first)
{
    int i;
    unsigned long current = p->indices[p->index];
    int first_index = p->first_index;
    for (i = 0; i < p->amount; i++)
    {
        int k = i;
        unsigned long start = p->indices[i];
        while (order[k] >= 0)
        {
            int from = order[k];
            order[k] = -1;
            if (from == i || from >= p->amount) { p->indices[k] = start; break; }
            p->indices[k] = p->indices[from];
            k = from;
        }
    }
    for (i = 0; i < p->amount; i++)
        if (p->indices[i] == current) { p->index = p->first_index = i; break; }
    if (first >= 0 && first < p->amount) first_index = first;
    p->first_index = first_index;
}

int main(void)
{
    static int list[MAXN], out[MAXN], out2[MAXN];
    int sizes[] = { 3, 12, 60, 400 };
    for (unsigned si = 0; si < sizeof sizes / sizeof sizes[0]; si++)
    {
        int na = sizes[si], n = make(na, na / 4 + 1);
        for (int i = 0; i < n; i++) list[i] = i;
        for (int i = n - 1; i > 0; i--) { int j = (int)(rnd() % (unsigned)(i + 1)), x = list[i]; list[i] = list[j]; list[j] = x; }
        int cur = (int)(rnd() % (unsigned)n);
        int first = lay(list, n, 777, cur, out);
        /* each album (or folder) one run, discs then tracks never going back */
        char *done = calloc((size_t)na, 1);
        for (int k = 0; k < n; k++)
        {
            const struct song *s = &songs[out[k]];
            if (k && songs[out[k - 1]].album == s->album) assert(sub_of(&songs[out[k - 1]]) <= sub_of(s));
            else { assert(!done[s->album]); done[s->album] = 1; }
        }
        free(done);
        /* the album playing starts at the first returned, and the song playing is in it */
        int at = -1;
        for (int k = 0; k < n; k++) if (out[k] == list[cur]) at = k;
        assert(at >= first && songs[out[first]].album == songs[list[cur]].album);
        assert(first == 0 || songs[out[first - 1]].album != songs[out[first]].album);
        /* the same seed on the list in another order: the same songs in the same order (a resume) */
        for (int i = 0; i < n; i++) list[i] = n - 1 - i;
        lay(list, n, 777, 0, out2);
        for (int k = 0; k < n; k++) assert(songs[out[k]].id == songs[out2[k]].id);
        /* other seeds: other album orders */
        if (na >= 12)
        {
            int firsts[20], different = 0;
            for (unsigned seed = 1; seed <= 20; seed++)
            {
                lay(list, n, seed * 2654435761u, 0, out2);
                firsts[seed - 1] = songs[out2[0]].album * 1000 + songs[out2[n / 2]].album;
                bool seen = false;
                for (unsigned j = 0; j + 1 < seed; j++) seen |= firsts[j] == firsts[seed - 1];
                different += !seen;
            }
            assert(different >= 15);
        }
        printf("PASS: %d albums, %d songs: one run each, in disc and track order, the playing album first at %d, the same order again from its seed\n", na, n, first);
    }
    {   /* one album: fewer than two groups */
        struct sl_as e[5];
        for (int i = 0; i < 5; i++) sl_as_key_song(&e[i], 9, 1, i + 1, i, i);
        assert(!sl_as_groups(e, 5));
        for (int i = 0; i < 5; i++) sl_as_key_path(&e[i], "/Music/Loose/a.flac", i);
        assert(!sl_as_groups(e, 5));
        sl_as_key_path(&e[4], "/Music/Other/a.flac", 4);
        assert(sl_as_groups(e, 5));
        printf("PASS: one album is not laid out (it would be the album in order)\n");
    }
    {   /* file names as track numbers */
        struct sl_as e;
        sl_as_key_path(&e, "/a/1-03 x.flac", 0); assert(e.sub == (1u << 16 | 3));
        sl_as_key_path(&e, "/a/07 x.flac", 0); assert(e.sub == (1u << 16 | 7));
        sl_as_key_path(&e, "/a/1999 - x.flac", 0); assert(e.sub == (1u << 16 | 1999));
        sl_as_key_path(&e, "/a/intro.flac", 0); assert(e.sub == 1u << 16);
        sl_as_key_path(&e, "noslash.flac", 0); assert(e.sub == 1u << 16);
        printf("PASS: a folder's songs by the number their names start with\n");
    }
    {   /* playlist_reorder's walk: every index once, the playing song kept, first_index set */
        for (int round = 0; round < 200; round++)
        {
            int n = 1 + (int)(rnd() % 300);
            struct pl p = { malloc(sizeof(unsigned long) * (size_t)n), n, (int)(rnd() % (unsigned)n), (int)(rnd() % (unsigned)n) };
            for (int i = 0; i < n; i++) p.indices[i] = (unsigned long)i * 37 + 5;
            unsigned long *was = malloc(sizeof(unsigned long) * (size_t)n);
            memcpy(was, p.indices, sizeof(unsigned long) * (size_t)n);
            int *order = malloc(sizeof(int) * (size_t)n), *keep = malloc(sizeof(int) * (size_t)n);
            for (int i = 0; i < n; i++) order[i] = i;
            for (int i = n - 1; i > 0; i--) { int j = (int)(rnd() % (unsigned)(i + 1)), x = order[i]; order[i] = order[j]; order[j] = x; }
            memcpy(keep, order, sizeof(int) * (size_t)n);
            unsigned long playing = p.indices[p.index];
            int first0 = p.first_index, first = round % 3 == 0 ? -1 : (int)(rnd() % (unsigned)n);
            reorder(&p, order, first);
            for (int k = 0; k < n; k++) assert(p.indices[k] == was[keep[k]] && order[k] == -1);
            assert(p.indices[p.index] == playing);
            assert(p.first_index == (first < 0 ? first0 : first));
            free(p.indices); free(was); free(order); free(keep);
        }
        printf("PASS: playlist_reorder's walk puts every index where asked, keeps the song playing and sets first_index\n");
    }
    return 0;
}
