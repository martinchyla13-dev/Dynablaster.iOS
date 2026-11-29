#ifndef DYNA_IO_H
#define DYNA_IO_H

#include <algorithm>
#include <array>
#include <atomic>
#include <cstdint>

namespace dyna {
enum Key { left, right, up, down, space, alt, rightAlt, control, enter, keyCount };

// DOS owns the emitted state. The frontend mutex serializes producers and the DOS poll.
class Input {
public:
    static constexpr unsigned actionLimit = 8;
    uint64_t dropped = 0, sent = 0;
private:
    struct State {
        bool desired = false, emitted = false, cooling = false;
        unsigned head = 0, pending = 0;
        uint32_t deadline = 0;
        std::array<unsigned, actionLimit> durations{};
    };
    std::array<State, keyCount> keys{};
public:
    void pulse(Key key, unsigned duration) {
        if (key < space || key >= keyCount) return;
        auto &slot = keys[key];
        if (slot.pending == actionLimit) { ++dropped; return; }
        slot.durations[(slot.head + slot.pending++) % actionLimit] =
            std::max(50u, std::min(duration, 500u));
    }

    void submit(Key key, bool down) {
        if (key < space) keys[key].desired = down;
        else if (down) pulse(key, key == space ? 100 : (key == enter ? 50 : 200));
    }

    void releaseAll() {
        for (auto &key : keys) {
            key.desired = false;
            key.head = key.pending = 0;
            key.cooling = false;
            key.deadline = 0;
        }
    }

    unsigned depth() const {
        unsigned count = 0;
        for (unsigned i = 0; i < keyCount; ++i)
            count += keys[i].pending + (i < space && keys[i].desired != keys[i].emitted);
        return count;
    }

    template <typename Ready, typename Emit>
    void service(uint32_t now, Ready ready, Emit emit) {
        const Key order[] = {control, alt, rightAlt, left, right, up, down, space, enter};
        for (Key key : order) {
            auto &slot = keys[key];
            if (!slot.emitted || slot.desired || (key >= space && slot.deadline && int32_t(now - slot.deadline) < 0))
                continue;
            if (!ready()) return;
            emit(key, false);
            ++sent;
            slot.emitted = false;
            if (key >= space) {
                slot.cooling = true;
                slot.deadline = now + 16;
            }
        }
        for (Key key : order) {
            auto &slot = keys[key];
            if (slot.emitted || (key < space ? !slot.desired : !slot.pending) ||
                (slot.cooling && int32_t(now - slot.deadline) < 0))
                continue;
            if (!ready()) return;
            emit(key, true);
            ++sent;
            slot.emitted = true;
            slot.cooling = false;
            if (key >= space) {
                --slot.pending;
                slot.deadline = now + slot.durations[slot.head];
                slot.head = (slot.head + 1) % actionLimit;
            }
        }
    }
};

struct TickHandler {
    void (*handler)();
    TickHandler *next;
};

inline unsigned tickCount(const TickHandler *head) {
    unsigned count = 0;
    for (; head; head = head->next) ++count;
    return count;
}

inline void clearTicks(TickHandler *&head) {
    while (head) {
        auto *entry = head;
        head = entry->next;
        delete entry;
    }
}

// SPSC PCM ring. DOS owns the write cursor; CoreAudio owns the read cursor.
// When full, reject the new block instead of modifying the reader's cursor.
template <unsigned Capacity>
class PCM {
    static_assert(Capacity && !(Capacity & (Capacity - 1)), "power of two capacity");
    std::array<int16_t, Capacity> data{};
    std::atomic<unsigned> read{0}, write{0};
public:
    unsigned push(const int16_t *source, unsigned count) {
        unsigned end = write.load(std::memory_order_relaxed);
        unsigned space = Capacity - (end - read.load(std::memory_order_acquire));
        if (count > space) return 0;
        for (unsigned i = 0; i < count; ++i) data[(end + i) & (Capacity - 1)] = source[i];
        write.store(end + count, std::memory_order_release);
        return count;
    }

    unsigned pop(int16_t *destination, unsigned count) {
        unsigned start = read.load(std::memory_order_relaxed);
        unsigned available = std::min(count, write.load(std::memory_order_acquire) - start);
        for (unsigned i = 0; i < available; ++i) destination[i] = data[(start + i) & (Capacity - 1)];
        read.store(start + available, std::memory_order_release);
        std::fill(destination + available, destination + count, 0);
        return available;
    }

    void discard() { // The reader must own the read cursor or be stopped.
        read.store(write.load(std::memory_order_acquire), std::memory_order_release);
    }

    void reset() { // Both endpoints must be stopped.
        read.store(0, std::memory_order_relaxed);
        write.store(0, std::memory_order_relaxed);
    }
};
}
#endif
