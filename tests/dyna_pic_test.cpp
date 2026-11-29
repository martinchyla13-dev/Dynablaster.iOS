#include "timer.h"
#include <cassert>
#include <cstdio>

static void keyboardTick() {}
static void mixerTick() {}

int main()
{
    for (unsigned session = 1; session <= 6; ++session) {
        TIMER_AddTickHandler(keyboardTick);
        TIMER_AddTickHandler(mixerTick);
        assert(TIMER_CountTickHandlers() == 2);
        TIMER_DelTickHandler(keyboardTick);
        TIMER_DelTickHandler(mixerTick);
        assert(TIMER_CountTickHandlers() == 0);
        // Exercise the end-of-session fallback with an unregistered owner.
        TIMER_AddTickHandler(mixerTick);
        TIMER_ClearTickHandlers();
        assert(TIMER_CountTickHandlers() == 0);
    }
    puts("Six sessions on the production PIC timer list: 2 active, 0 after every teardown.");
}
