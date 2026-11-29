/* Dispose of the DOSBox tick list between Android sessions in one process. */
#include "../../../../../dosbox/src/hardware/pic.cpp"

unsigned dosTimerHandlerCount() {
    unsigned count = 0;
    for (auto *timer = firstticker; timer; timer = timer->next) ++count;
    return count;
}

void clearDosTimerHandlers() {
    while (firstticker) {
        auto *timer = firstticker;
        firstticker = timer->next;
        delete timer;
    }
}
