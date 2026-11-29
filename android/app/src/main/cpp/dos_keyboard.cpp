/* Admission control for the emulated keyboard's finite scan-code FIFO. */
#include "../../../../../dosbox/src/hardware/keyboard.cpp"

bool dosKeyboardHasRoom() {
    // Leave room for extended codes, guest controller responses and typematic.
    return keyb.used <= KEYBUFSIZE - 8;
}

// Diagnostic reads use the real keyboard controller, including its IRQ/FIFO timing.
void traceDosPortRead(Bitu tick, unsigned scan, bool extended);

namespace {
bool extendedRead;
Bitu readAndroidKeyboard(Bitu port, Bitu size) {
    const bool pending = keyb.p60changed;
    const Bitu scan = read_p60(port, size);
    if (pending) {
        if (scan == 0xe0) extendedRead = true;
        else {
            traceDosPortRead(PIC_Ticks, scan, extendedRead);
            extendedRead = false;
        }
    }
    return scan;
}
}

void installDosKeyboardTrace() {
    extendedRead = false;
    IO_RegisterReadHandler(0x60, readAndroidKeyboard, IO_MB);
}

void sendDosKey(KBD_KEYS key, bool down, bool repeat) {
    const auto previous = keyb.repeat;
    KEYBOARD_AddKey(key, down);
    // Configurable action pulses must stay single, even at the typematic threshold.
    if (down && !repeat) keyb.repeat = previous;
}
