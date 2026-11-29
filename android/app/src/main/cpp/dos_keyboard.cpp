/* Admission control for the emulated keyboard's finite scan-code FIFO. */
#include "../../../../../dosbox/src/hardware/keyboard.cpp"

bool dosKeyboardHasRoom() {
    // Leave room for extended codes, guest controller responses and typematic.
    return keyb.used <= KEYBUFSIZE - 8;
}
