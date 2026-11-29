/* Android platform services for the DOSBox mixer. GPL-2.0-or-later. */
#include "platform.h"
#include <SDL.h>
#include <aaudio/AAudio.h>
#include <chrono>
#include <atomic>
#include <mutex>
#include <thread>
#include <cstring>
#include <condition_variable>
#include <array>
#include <algorithm>
#include <android/log.h>

namespace {
using Clock = std::chrono::steady_clock;
const auto epoch = Clock::now();
// Only PCM crosses between the DOS thread and AAudio. The real-time
// callback never waits for the producer or touches emulated hardware.
std::mutex pcmLock;
constexpr size_t capacity = 8192;
std::array<int16_t, capacity> pcm{};
std::array<int16_t, capacity> block{};
size_t readAt, queued;
AAudioStream *audioStream;
SDL_AudioSpec spec;
std::atomic<float> volume{1};
std::atomic<bool> hasSignal{false}, active{false}, muted{false}, disconnected{false};
std::atomic<unsigned> callbacks{0}, dropped{0}, underruns{0};
std::mutex outputLock;
std::condition_variable outputChanged;
std::thread outputThread;
bool outputStopping;
#ifndef NDEBUG
std::atomic<bool> suppressOutput{false};
#endif

aaudio_data_callback_result_t mix(AAudioStream *, void *, void *data, int32_t frames) {
    const size_t samples = static_cast<size_t>(frames) * 2;
    auto out = static_cast<int16_t *>(data);
    memset(out, 0, samples * sizeof(*out));
    ++callbacks;
    if (muted) return AAUDIO_CALLBACK_RESULT_CONTINUE;
    std::unique_lock lock(pcmLock, std::try_to_lock);
    if (!lock.owns_lock()) return AAUDIO_CALLBACK_RESULT_CONTINUE;
    const size_t count = std::min(samples, queued);
    if (count < samples) ++underruns;
    const float gain = volume.load();
    bool nonzero = false;
    for (size_t i = 0; i < count; ++i) {
        out[i] = static_cast<int16_t>(pcm[(readAt + i) % capacity] * gain);
        nonzero |= out[i] != 0;
    }
    readAt = (readAt + count) % capacity;
    queued -= count;
    if (nonzero) hasSignal = true;
    return AAUDIO_CALLBACK_RESULT_CONTINUE;
}

void audioError(AAudioStream *, void *, aaudio_result_t error) {
    active = false;
    disconnected = true;
    outputChanged.notify_one();
    __android_log_print(ANDROID_LOG_WARN, "DynaAudio", "AAudio error %d", error);
}

void closeOutput() {
    if (audioStream) {
        AAudioStream_close(audioStream);
        audioStream = nullptr;
    }
    active = false;
    hasSignal = false;
    const std::lock_guard lock(pcmLock);
    readAt = queued = 0;
}

bool openOutput() {
    AAudioStreamBuilder *builder;
    if (AAudio_createStreamBuilder(&builder) != AAUDIO_OK) return false;
    AAudioStreamBuilder_setDirection(builder, AAUDIO_DIRECTION_OUTPUT);
    AAudioStreamBuilder_setUsage(builder, AAUDIO_USAGE_GAME);
    AAudioStreamBuilder_setFormat(builder, AAUDIO_FORMAT_PCM_I16);
    AAudioStreamBuilder_setSampleRate(builder, spec.freq);
    AAudioStreamBuilder_setChannelCount(builder, 2);
    AAudioStreamBuilder_setFramesPerDataCallback(builder, spec.samples);
    AAudioStreamBuilder_setDataCallback(builder, mix, nullptr);
    AAudioStreamBuilder_setErrorCallback(builder, audioError, nullptr);
    const auto result = AAudioStreamBuilder_openStream(builder, &audioStream);
    AAudioStreamBuilder_delete(builder);
    if (result != AAUDIO_OK) { audioStream = nullptr; return false; }
    if (AAudioStream_getSampleRate(audioStream) != spec.freq ||
        AAudioStream_getFormat(audioStream) != AAUDIO_FORMAT_PCM_I16 ||
        AAudioStream_getChannelCount(audioStream) != 2) {
        closeOutput();
        return false;
    }
    return true;
}

void runOutput() {
    std::unique_lock lock(outputLock);
    while (!outputStopping) {
#ifndef NDEBUG
        if (suppressOutput) {
            lock.unlock();
            if (audioStream) {
                closeOutput();
                __android_log_print(ANDROID_LOG_INFO, "DynaAudio", "Test: detached output");
            }
            lock.lock();
            outputChanged.wait(lock, [] { return outputStopping || !suppressOutput; });
            continue;
        }
#endif
        if (!audioStream || disconnected) {
            lock.unlock();
            closeOutput();
            disconnected = false;
            if (openOutput()) active = AAudioStream_requestStart(audioStream) == AAUDIO_OK;
            if (!active) disconnected = true;
            __android_log_print(ANDROID_LOG_INFO, "DynaAudio", "AAudio output active=%d", audioActive());
            lock.lock();
            if (disconnected) {
                outputChanged.wait_for(lock, std::chrono::seconds(2), [] {
                    return outputStopping
#ifndef NDEBUG
                        || suppressOutput
#endif
                        ;
                });
            }
        } else {
            outputChanged.wait_for(lock, std::chrono::seconds(1), [] {
                return outputStopping || disconnected
#ifndef NDEBUG
                    || suppressOutput
#endif
                    ;
            });
        }
    }
    lock.unlock();
    closeOutput();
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
    if (!requested->samples || requested->samples * 2 > capacity) return -1;
    spec = *requested;
    *obtained = spec;
    hasSignal = false;
    callbacks = dropped = underruns = 0;
    disconnected = false;
    try {
        outputStopping = false;
        outputThread = std::thread(runOutput);
    } catch (...) {
        return -1;
    }
    return 0;
}

void SDL_PauseAudio(int paused) {
    muted = paused != 0;
    if (paused) {
        const std::lock_guard lock(pcmLock);
        readAt = queued = 0;
    }
}

// Mixer calls are serialized by the DOS thread.
void SDL_LockAudio() {}
void SDL_UnlockAudio() {}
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
    if (!outputThread.joinable()) return;
    {
        const std::lock_guard lock(outputLock);
        outputStopping = true;
    }
    outputChanged.notify_one();
    outputThread.join();
}

void setAudioVolume(float gain) { volume.store(gain); }
bool audioActive() { return active.load(); }
bool audioHasSignal() { return hasSignal.load(); }


void pumpAudio() {
    const size_t samples = spec.samples * 2;
    const size_t bytes = samples * sizeof(int16_t);
    memset(block.data(), 0, bytes);
    spec.callback(spec.userdata, reinterpret_cast<Uint8 *>(block.data()), bytes);
    if (muted || !active || disconnected) return;
    const std::lock_guard lock(pcmLock);
    if (samples > capacity - queued) {
        ++dropped;
        return;
    }
    for (size_t i = 0; i < samples; ++i) pcm[(readAt + queued + i) % capacity] = block[i];
    queued += samples;
}

void audioDiagnostics(unsigned &count, unsigned &drops, unsigned &underflows) {
    count = callbacks.load();
    drops = dropped.load();
    underflows = underruns.load();
}


#ifndef NDEBUG
void suppressAudioOutputForTest(bool suppress) {
    const std::lock_guard lock(outputLock);
    suppressOutput = suppress;
    outputChanged.notify_one();
}
#endif
