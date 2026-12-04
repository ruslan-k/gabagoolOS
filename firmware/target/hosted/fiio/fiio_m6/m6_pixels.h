#ifndef M6_PIXELS_H
#define M6_PIXELS_H
#include <stdint.h>

/* LVGL stays RGB565; the verified DECON window consumes byte-ordered RGBA. */
static inline void m6_rgb565_rgba(uint16_t v, uint8_t p[4]) {
    unsigned r = (v >> 11) & 31, g = (v >> 5) & 63, b = v & 31;
    p[0] = (r << 3) | (r >> 2);
    p[1] = (g << 2) | (g >> 4);
    p[2] = (b << 3) | (b >> 2);
    p[3] = 255;
}
struct m6_dirty { int x1, y1, x2, y2; };
static inline void m6_dirty_add(struct m6_dirty *d, int x1, int y1, int x2, int y2) {
    if (d->x2 < 0) { *d = (struct m6_dirty){x1,y1,x2,y2}; return; }
    if (x1 < d->x1) d->x1 = x1;
    if (y1 < d->y1) d->y1 = y1;
    if (x2 > d->x2) d->x2 = x2;
    if (y2 > d->y2) d->y2 = y2;
}
#endif
