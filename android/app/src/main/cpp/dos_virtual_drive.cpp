/* Session cleanup for the shared DOSBox implementation. GPL-2.0-or-later. */
#include "../../../../../dosbox/src/dos/drive_virtual.cpp"

void clearDosVirtualDrive() {
    while (first_file) {
        auto file = first_file;
        first_file = file->next;
        delete file;
    }
}
