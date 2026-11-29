#include "../dosbox/src/ios/dyna_bomb_model.h"
#include <cassert>
#include <chrono>
#include <cstdio>

int main()
{
    constexpr int w = 640, h = 400, tw = 16, th = 16;
    constexpr uint32_t floor = 0xff635425, first = 0xff808010, second = 0xff106090;
    constexpr uint32_t actor = 0xffe31122, photoColor = 0xff2399dd;
    std::vector<uint32_t> background(tw*th, floor);
    auto makeTile = [&](uint32_t color) {
        auto bomb = background;
        for (int y = 4; y < 12; ++y)
            for (int x = 5; x < 11; ++x) bomb[y*tw+x] = color;
        DynaBombRect box;
        assert(dyna::silhouette(bomb.data(), background.data(), tw, th, tw, tw, box));
        assert(box.x == 5 && box.y == 4 && box.w == 6 && box.h == 8);
        return dyna::BombTile{tw, th, w, h, 0, 0, box, bomb, background};
    };
    auto a = makeTile(first), b = makeTile(second);
    std::vector<uint32_t> frame(w*h, floor);
    auto place = [&](const dyna::BombTile &sample, int x, int y) {
        for (int row = 0; row < th; ++row)
            std::copy_n(sample.bomb.data()+row*tw, tw, frame.data()+(y+row)*w+x);
    };
    place(a, 32, 32);
    place(b, 48, 32);
    place(a, 96, 32);
    frame[40*w+104] = actor;
    place(a, 128, 32);
    frame[39*w+136] ^= 0x020000; // Small color variation.
    frame[83*w+160] = actor;
    DynaBombRect selected = {}, empty = {};
    assert(dyna::fit(frame.data(), w, h, tw, th, 39, 41, 72, 39, selected, empty));
    assert(selected.w == empty.w && selected.h == empty.h);
    assert(selected.x <= 37 && selected.x + selected.w > 42);
    assert(!dyna::snap(-1, 6, w, h, tw, th, 0, 0, selected));

    std::vector<uint32_t> grid(128 * 96);
    for (int y = 0; y < 96; ++y)
        for (int x = 0; x < 128; ++x)
            grid[y*128+x] = 0xff000000u | unsigned((x%16) + 32*(y%16));
    assert(dyna::estimate(grid.data(), 128, 96, true) == 16);
    assert(dyna::estimate(grid.data(), 128, 96, false) == 16);
    auto result = frame;
    const uint32_t photo[4] = {0, photoColor, photoColor, photoColor};
    assert(dyna::composite(result.data(), w, h, a, photo, 2));
    assert(dyna::composite(result.data(), w, h, b, photo, 2));
    assert(result[36*w+37] == floor && result[36*w+41] == photoColor);
    assert(result[36*w+57] == photoColor);
    assert(result[36*w+137] == photoColor);
    assert(result[40*w+104] == actor && result[36*w+101] == first);
    assert(result[83*w+160] == actor);
    assert(!dyna::composite(result.data(), w, h, a, photo, 2));
    assert(!dyna::composite(frame.data(), w-1, h, a, photo, 2));
    auto invalid = a.bomb;
    invalid[tw-1] = actor;
    assert(!dyna::silhouette(invalid.data(), background.data(), tw, th, tw, tw, selected));

    auto start = std::chrono::steady_clock::now();
    for (int i = 0; i < 1000; ++i) {
        std::copy(frame.begin(), frame.end(), result.begin());
        assert(dyna::composite(result.data(), w, h, a, photo, 2));
        assert(dyna::composite(result.data(), w, h, b, photo, 2));
    }
    auto ms = std::chrono::duration_cast<std::chrono::milliseconds>(std::chrono::steady_clock::now()-start).count();
    std::printf("Calibration, two variants, background, transparency and actor rejection passed; 1000 host passes at 640x400: %lld ms.\n", (long long)ms);
}
