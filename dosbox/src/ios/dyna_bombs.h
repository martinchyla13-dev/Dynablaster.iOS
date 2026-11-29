#ifndef DYNA_BOMBS_H
#define DYNA_BOMBS_H

#include <stdint.h>
#include <stddef.h>

typedef struct {
    int w, h, frameW, frameH, x, y;
    const uint32_t *bomb, *empty;
} DynaBombSample;

typedef struct { int x, y, w, h; } DynaBombRect;

#ifdef __cplusplus
extern "C" {
#endif
int dyna_bomb_validate(DynaBombSample sample, DynaBombRect *silhouette);
int dyna_bomb_estimate(const uint32_t *pixels, int w, int h, int horizontal);
int dyna_bomb_snap(int x, int y, int w, int h, int tileW, int tileH, int phaseX, int phaseY, DynaBombRect *out);
int dyna_bomb_fit(const uint32_t *pixels, int w, int h, int tileW, int tileH,
                  int bombX, int bombY, int emptyX, int emptyY, DynaBombRect *bomb, DynaBombRect *empty);
void dyna_bomb_configure(const uint32_t *photo, int size, const DynaBombSample *samples, size_t count);
size_t dyna_bomb_copy_frame(uint32_t *buffer, size_t capacity, int *w, int *h);
void dyna_bomb_capture(void);
void dyna_bomb_clear_frame(void);
unsigned dyna_bomb_present_count(void);
#ifdef __cplusplus
}
#endif
#endif
