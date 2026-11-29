/* Keep the DOSBox mixer and its emulated device state on the DOS thread. */
#include "../../../../../dosbox/src/hardware/mixer.cpp"
#include "platform.h"

void drainDosAudio() {
    // Service the mixer even if the host audio route stops consuming samples.
    if (!mixer.nosound && mixer.done >= mixer.blocksize + mixer.min_needed)
        pumpAudio();
}
