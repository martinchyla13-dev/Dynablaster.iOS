#include "../dosbox/src/ios/dyna_io.h"
#include <cassert>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <thread>

int main(int argc, char **argv)
{
    using namespace std::chrono;
    using namespace dyna;
    unsigned seconds = argc > 1 ? std::strtoul(argv[1], nullptr, 10) : 0;
    auto start = steady_clock::now();
    Input input;
    for (int i = 0; i < 40; ++i) {
        input.submit(space, true);
        input.submit(space, false);
    }
    input.submit(right, true);
    input.submit(alt, true);
    input.submit(alt, false);
    assert(input.depth() == 10 && input.dropped == 32);
    unsigned altAt = 0;
    bool rightHeld = false;
    unsigned live = 0;
    for (unsigned t = 1; t <= 1000; ++t) {
        input.service(t, [&]{ return t >= 15; }, [&](Key key, bool down) {
            if (key == alt && down) altAt = t;
            if (key == right) rightHeld = down;
            live += down ? 1 : -1;
        });
    }
    assert(altAt == 15 && rightHeld && live == 1 && input.depth() == 0);
    input.releaseAll();
    input.service(1001, []{return true;}, [&](Key, bool down){ assert(!down); --live; });
    assert(live == 0);
    for (unsigned duration : {50u, 100u, 200u, 500u}) {
        Input timing;
        timing.pulse(control, duration);
        timing.pulse(rightAlt, duration);
        unsigned releases = 0;
        for (unsigned tick = 1; tick <= duration + 1; ++tick)
            timing.service(tick, []{ return true; }, [&](Key, bool down) {
                if (down) assert(tick == 1);
                else { assert(tick == duration + 1); ++releases; }
            });
        assert(releases == 2 && timing.depth() == 0);
    }
    TickHandler *ticks = nullptr;
    for (int i = 0; i < 6; ++i) {
        ticks = new TickHandler{nullptr, ticks};
        ticks = new TickHandler{nullptr, ticks};
        assert(tickCount(ticks) == 2);
        clearTicks(ticks);
        assert(tickCount(ticks) == 0);
    }

    PCM<4096> pcm;
    std::atomic<bool> stop{false}, route{true};
    std::atomic<unsigned> reads{0};
    std::thread consumer([&] {
        int16_t buffer[128];
        while (!stop) {
            if (route) {
                unsigned available = pcm.pop(buffer, 128);
                assert(available == 0 || available == 128);
                for (unsigned i = 0; i < available; ++i) assert(buffer[i] == 123);
                for (unsigned i = available; i < 128; ++i) assert(buffer[i] == 0);
                ++reads;
            }
            std::this_thread::sleep_for(milliseconds(2));
        }
    });
    int16_t frame[128];
    std::fill(frame, frame + 128, 123);
    uint64_t iterations = 0, blocked = 0;
    unsigned interruptions = 0;
    auto next = steady_clock::now();
    do {
        unsigned phase = iterations % 120;
        if (phase == 0) { route = false; ++interruptions; }
        if (phase == 45) route = true;
        if (!pcm.push(frame, 128)) ++blocked;
        if (phase == 1 || phase == 65) {
            for (Key key : {space, alt}) {
                input.submit(key, true);
                input.submit(key, false);
            }
        }
        unsigned current = iterations * 3 + 1002;
        input.service(current, []{return true;}, [](Key, bool){});
        assert(input.depth() <= 2 * Input::actionLimit);
        ++iterations;
        next += milliseconds(3);
        std::this_thread::sleep_until(next);
    } while (steady_clock::now() < start + (seconds ? std::chrono::seconds(seconds) : milliseconds(450)));
    stop = true;
    consumer.join();
    assert(blocked && reads);
    auto elapsed = duration_cast<milliseconds>(steady_clock::now() - start).count();
    std::printf("elapsed=%lld ms iterations=%llu simulated route losses=%u full PCM blocks=%llu guest key events=%llu dropped input=%llu\n",
                (long long)elapsed, (unsigned long long)iterations, interruptions, (unsigned long long)blocked,
                (unsigned long long)input.sent, (unsigned long long)input.dropped);
}
