/* Session cleanup for the shared DOSBox implementation. GPL-2.0-or-later. */
#include "../../../../../dosbox/src/dos/drive_virtual.cpp"

void clearDosVirtualDrive() {
    while (first_file) {
        auto file = first_file;
        first_file = file->next;
        // AUTOEXEC points into the shell's static buffer. Other entries are
        // generated DOS commands allocated by PROGRAMS_MakeFile.
        if (strcmp(file->name, "AUTOEXEC.BAT") != 0) free(file->data);
        delete file;
    }
}
