/* Session cleanup for the shared DOSBox implementation. GPL-2.0-or-later. */
#include "../../../../../dosbox/src/misc/programs.cpp"

void clearDosPrograms() {
    internal_progs.clear();
}
