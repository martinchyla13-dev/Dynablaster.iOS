/* Android platform services for the DOSBox mixer. GPL-2.0-or-later. */
#include "platform.h"
#include <SDL.h>
#include <aaudio/AAudio.h>
#include <chrono>
#include <atomic>
#include <mutex>
#include <thread>
#include <cstring>

namespace {
using Clock = std::chrono::steady_clock;
const auto epoch = Clock::now();
std::mutex audioMutex;
AAudioStream *audioStream;
SDL_AudioSpec spec;
std::atomic<float> volume{1};
std::atomic<bool> hasSignal{false};
std::atomic<bool> active{false};

aaudio_data_callback_result_t mix(AAudioStream *, void *, void *data, int32_t frames) {
    const int samples = frames * 2;
    const int bytes = samples * sizeof(int16_t);
    const std::lock_guard lock(audioMutex);
    memset(data, 0, bytes);
    spec.callback(spec.userdata, static_cast<Uint8 *>(data), bytes);
    auto pcm = static_cast<int16_t *>(data);
    const float gain = volume.load();
    for (int i = 0; i < samples; ++i) {
        pcm[i] = static_cast<int16_t>(pcm[i] * gain);
        if (pcm[i] != 0 && !hasSignal.load(std::memory_order_relaxed)) hasSignal.store(true);
    }
    return AAUDIO_CALLBACK_RESULT_CONTINUE;
}
}

struct SDL_mutex { std::mutex lock; };

extern "C" {
Uint32 SDL_GetTicks() {
    return std::chrono::duration_cast<std::chrono::milliseconds>(Clock::now() - epoch).count();
}

void SDL_Delay(Uint32 ms) { std::this_thread::sleep_for(std::chrono::milliseconds(ms)); }
SDL_mutex *SDL_CreateMutex() { return new SDL_mutex; }
void SDL_DestroyMutex(SDL_mutex *mutex) { delete mutex; }
int SDL_mutexP(SDL_mutex *mutex) { mutex->lock.lock(); return 0; }
int SDL_mutexV(SDL_mutex *mutex) { mutex->lock.unlock(); return 0; }

int SDL_OpenAudio(SDL_AudioSpec *requested, SDL_AudioSpec *obtained) {
    AAudioStreamBuilder *builder;
    if (AAudio_createStreamBuilder(&builder) != AAUDIO_OK) return -1;
    spec = *requested;
    AAudioStreamBuilder_setDirection(builder, AAUDIO_DIRECTION_OUTPUT);
    AAudioStreamBuilder_setUsage(builder, AAUDIO_USAGE_GAME);
    AAudioStreamBuilder_setFormat(builder, AAUDIO_FORMAT_PCM_I16);
    AAudioStreamBuilder_setSampleRate(builder, spec.freq);
    AAudioStreamBuilder_setChannelCount(builder, 2);
    AAudioStreamBuilder_setFramesPerDataCallback(builder, spec.samples);
    AAudioStreamBuilder_setDataCallback(builder, mix, nullptr);
    const auto result = AAudioStreamBuilder_openStream(builder, &audioStream);
    AAudioStreamBuilder_delete(builder);
    if (result != AAUDIO_OK) return -1;
    *obtained = spec;
    obtained->freq = AAudioStream_getSampleRate(audioStream);
    hasSignal.store(false);
    return 0;
}

void SDL_PauseAudio(int paused) {
    if (!audioStream) return;
    if (paused) {
        AAudioStream_requestPause(audioStream);
        active.store(false);
    } else {
        active.store(AAudioStream_requestStart(audioStream) == AAUDIO_OK);
    }
}

void SDL_LockAudio() { audioMutex.lock(); }
void SDL_UnlockAudio() { audioMutex.unlock(); }
char *SDL_GetError() {
    static char message[] = "Android AAudio";
    return message;
}

// Android has no physical DOS CD drive. DOSBox's image backend remains available.
int SDL_CDNumDrives() { return 0; }
const char *SDL_CDName(int) { return nullptr; }
SDL_CD *SDL_CDOpen(int) { return nullptr; }
CDstatus SDL_CDStatus(SDL_CD *) { return CD_TRAYEMPTY; }
int SDL_CDPlay(SDL_CD *, int, int) { return -1; }
int SDL_CDPause(SDL_CD *) { return -1; }
int SDL_CDResume(SDL_CD *) { return -1; }
int SDL_CDStop(SDL_CD *) { return -1; }
int SDL_CDEject(SDL_CD *) { return -1; }
void SDL_CDClose(SDL_CD *) {}
}

void closeAudio() {
    if (!audioStream) return;
    AAudioStream_close(audioStream);
    audioStream = nullptr;
    active.store(false);
}

void setAudioVolume(float gain) { volume.store(gain); }
bool audioActive() { return active.load(); }
bool audioHasSignal() { return hasSignal.load(); }
