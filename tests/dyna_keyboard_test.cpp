#include "../dosbox/src/hardware/keyboard.cpp"
#include "../dosbox/src/ios/dyna_io.h"
#include <cassert>
#include <cstdio>

MachineType machine = MCH_VGA;
static PIC_EventHandler scheduled = nullptr;
void PIC_ActivateIRQ(Bitu) {}
void PIC_AddEvent(PIC_EventHandler handler, float, Bitu) { scheduled = handler; }
void PIC_RemoveEvents(PIC_EventHandler handler) { if (scheduled == handler) scheduled = nullptr; }
void E_Exit(const char *, ...) { std::abort(); }

int main()
{
    using namespace dyna;
    Input input;
    for (unsigned i = 0; i < KEYBUFSIZE; ++i) KEYBOARD_AddKey(KBD_space, i % 2 == 0);
    assert(!KEYBOARD_HasInputRoom());
    for (unsigned i = 0; i < 40; ++i) {
        input.submit(space, true);
        input.submit(space, false);
    }
    input.submit(right, true);
    input.submit(alt, true);
    input.submit(alt, false);

    unsigned deadline = 0, altMake = 0, altBreak = 0, spaceAfterAlt = 0;
    bool moving = false, overlap = false;
    const KBD_KEYS map[] = {KBD_left, KBD_right, KBD_up, KBD_down, KBD_space, KBD_leftalt};
    for (unsigned ms = 1; ms <= 1300; ++ms) {
        if (KEYBOARD_HasInputRoom() && !deadline) deadline = ms;
        input.service(ms, KEYBOARD_HasInputRoom,
            [&](Key key, bool down) { KEYBOARD_AddKey(map[key], down); });
        if (scheduled) {
            auto transfer = scheduled;
            scheduled = nullptr;
            transfer(0);
            auto byte = read_p60(0, 0);
            if (byte == 0x38) altMake = ms;
            if (byte == 0xb8) altBreak = ms;
            if (byte == 0x4d) moving = true;
            if (byte == 0x39 && altMake) {
                ++spaceAfterAlt;
                overlap |= moving && !altBreak;
            }
        }
        if (ms == 1200) input.releaseAll();
    }
    assert(deadline == 9);
    assert(altMake == 33 && altBreak > altMake);
    assert(spaceAfterAlt == Input::actionLimit && overlap);
    assert(input.depth() == 0 && keyb.used == 0 && input.dropped == 32);
    KEYBOARD_ClrBuffer();
    KEYBOARD_AddKey(KBD_right, true);
    KEYBOARD_AddKeyWithRepeat(KBD_leftctrl, true, false);
    KEYBOARD_AddKeyWithRepeat(KBD_rightalt, true, false);
    KEYBOARD_AddKeyWithRepeat(KBD_leftctrl, false, false);
    KEYBOARD_AddKeyWithRepeat(KBD_rightalt, false, false);
    assert(keyb.repeat.key == KBD_right);
    const unsigned expected[] = {0xe0, 0x4d, 0x1d, 0xe0, 0x38, 0x9d, 0xe0, 0xb8};
    for (unsigned byte : expected) {
        assert(scheduled);
        auto transfer = scheduled;
        scheduled = nullptr;
        transfer(0);
        assert(read_p60(0, 0) == byte);
    }
    std::printf("Actual keyboard FIFO, simulated 1 ms IRQ reads: admission=%u ms, left Alt read=%u ms, concurrent Space=%u.\n",
                deadline, altMake, spaceAfterAlt);
}
