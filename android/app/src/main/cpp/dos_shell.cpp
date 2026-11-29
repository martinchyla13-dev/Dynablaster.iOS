/* Session cleanup for the shared DOSBox implementation. GPL-2.0-or-later. */
#include "../../../../../dosbox/src/shell/shell.cpp"

void clearDosShell() {
    if (first_shell) {
        while (first_shell->bf) delete first_shell->bf;
        delete first_shell;
        first_shell = nullptr;
    }
    delete test;
    test = nullptr;
}
