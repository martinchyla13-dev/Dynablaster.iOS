// SPDX-License-Identifier: GPL-2.0-or-later
#ifndef DYNA_BOMB_MODEL_H
#define DYNA_BOMB_MODEL_H
#include "dyna_bombs.h"
#include <algorithm>
#include <climits>
#include <cmath>
#include <vector>

namespace dyna {
inline bool nearPixel(uint32_t a, uint32_t b)
{
    if (a == b) return true;
    for (unsigned shift : {0u, 8u, 16u})
        if (std::abs(int((a >> shift) & 255) - int((b >> shift) & 255)) > 4) return false;
    return true;
}

inline bool validDimensions(int w, int h) { return w >= 8 && h >= 8 && w <= 80 && h <= 80; }

inline bool silhouette(const uint32_t *a, const uint32_t *b, int w, int h,
                       int strideA, int strideB, DynaBombRect &rect)
{
    unsigned dissimilar = 0;
    int left = w, right = 0, top = h, bottom = 0;
    for (int y = 0; y < h; ++y)
        for (int x = 0; x < w; ++x) {
            if (nearPixel(a[y * strideA + x], b[y * strideB + x])) continue;
            if (!x || !y || x == w - 1 || y == h - 1) return false;
            ++dissimilar;
            left = std::min(left, x); right = std::max(right, x + 1);
            top = std::min(top, y); bottom = std::max(bottom, y + 1);
        }
    rect = {left, top, right - left, bottom - top};
    return dissimilar >= 8 && dissimilar <= unsigned(w * h * 3 / 4);
}

inline int modulo(int value, int period) { return (value % period + period) % period; }
inline bool snap(int x, int y, int w, int h, int tw, int th, int phaseX, int phaseY, DynaBombRect &out)
{
    out = {};
    if (!validDimensions(tw, th) || x < 0 || y < 0 || x >= w || y >= h) return false;
    int left = x - modulo(x - phaseX, tw), top = y - modulo(y - phaseY, th);
    if (left < 0 || top < 0 || left + tw > w || top + th > h) return false;
    out = {left, top, tw, th};
    return true;
}

inline bool fit(const uint32_t *pixels, int w, int h, int tw, int th, int bx, int by,
                int ex, int ey, DynaBombRect &bomb, DynaBombRect &empty)
{
    if (!pixels || !validDimensions(tw, th)) return false;
    int best = INT_MAX;
    for (int py = 0; py < th; ++py)
        for (int px = 0; px < tw; ++px) {
            DynaBombRect a, b, box;
            if (!snap(bx, by, w, h, tw, th, px, py, a) || !snap(ex, ey, w, h, tw, th, px, py, b) ||
                (a.x == b.x && a.y == b.y)) continue;
            const int dx = a.x + tw/2 - bx, dy = a.y + th/2 - by;
            const int ux = b.x + tw/2 - ex, uy = b.y + th/2 - ey;
            const int score = dx*dx + dy*dy + ux*ux + uy*uy;
            if (score >= best || !silhouette(pixels + a.y*w+a.x, pixels + b.y*w+b.x, tw, th, w, w, box))
                continue;
            best = score; bomb = a; empty = b;
        }
    return best != INT_MAX;
}

inline int estimate(const uint32_t *pixels, int w, int h, bool horizontal)
{
    int best = 0;
    double confidence = .45;
    for (int step = 8; step <= std::min(horizontal ? w/3 : h/3, 64); ++step) {
        unsigned hits = 0, edges = 0;
        int dx = horizontal ? step : 0, dy = horizontal ? 0 : step, neighbor = horizontal ? 1 : w;
        for (int y = 12; y + dy + 1 < h; y += 3)
            for (int x = 3; x + dx + 1 < w; x += 3) {
                int i = y*w+x, j = i + dy*w+dx;
                if (pixels[i] == pixels[i + neighbor]) continue;
                ++edges;
                if (pixels[i] == pixels[j] && pixels[i+neighbor] == pixels[j+neighbor]) ++hits;
            }
        double score = edges < 32 ? 0 : double(hits)/edges - (step-8)*.007;
        if (score > confidence) { confidence = score; best = step; }
    }
    return best;
}

struct BombTile {
    int w, h, frameW, frameH, phaseX, phaseY;
    DynaBombRect box;
    std::vector<uint32_t> bomb, empty;
};

inline uint32_t over(uint32_t photo, uint32_t background)
{
    unsigned inverse = 255 - (photo >> 24);
    uint32_t result = 0xff000000u;
    for (unsigned shift : {0u, 8u, 16u})
        result |= std::min(255u, ((photo >> shift) & 255) +
                           (((background >> shift) & 255)*inverse + 127)/255) << shift;
    return result;
}

inline bool composite(uint32_t *pixels, int w, int h, const BombTile &tile,
                      const uint32_t *photo, int size)
{
    if (w != tile.frameW || h != tile.frameH) return false;
    bool changed = false;
    int ax = tile.box.x, ay = tile.box.y;
    // Search the learned grid only. Full tile comparison rejects actors or effects over a bomb.
    for (int y = tile.phaseY; y + tile.h <= h; y += tile.h)
        for (int x = tile.phaseX; x + tile.w <= w; x += tile.w) {
            uint32_t *at = pixels + y*w+x;
            if (!nearPixel(at[ay*w+ax], tile.bomb[ay*tile.w+ax])) continue;
            bool match = true;
            for (int row = 0; row < tile.h && match; ++row)
                for (int col = 0; col < tile.w; ++col)
                    if (!nearPixel(at[row*w+col], tile.bomb[row*tile.w+col])) { match = false; break; }
            if (!match) continue;
            for (int row = 0; row < tile.h; ++row)
                std::copy_n(tile.empty.data() + row*tile.w, tile.w, at + row*w);
            for (int row = 0; row < tile.box.h; ++row)
                for (int col = 0; col < tile.box.w; ++col) {
                    uint32_t &out = at[(ay+row)*w+ax+col];
                    out = over(photo[(row*size/tile.box.h)*size+col*size/tile.box.w], out);
                }
            changed = true;
        }
    return changed;
}
}
#endif
