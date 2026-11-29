/* Android frontend for the DOSBox core. GPL-2.0-or-later. */
#include <jni.h>
#include <android/log.h>
#include <SDL.h>
#include <algorithm>
#include <array>
#include <atomic>
#include <chrono>
#include <condition_variable>
#include <cstdarg>
#include <deque>
#include <mutex>
#include <string>
#include <vector>
#include "dosbox.h"
#include "dos_inc.h"
#include "control.h"
#include "programs.h"
#include "setup.h"
#include "video.h"
#include "render.h"
#include "vga.h"
#include "mapper.h"
#include "keyboard.h"
#include "pic.h"
#include "DynaControlGeometry.h"
#include "platform.h"
bool dosKeyboardHasRoom();
void installDosKeyboardTrace();
void sendDosKey(KBD_KEYS key, bool down, bool repeat);
unsigned dosTimerHandlerCount();
void clearDosTimerHandlers();
void clearDosShell();
void clearDosPrograms();
void clearDosVirtualDrive();

namespace {
struct StopSession {};

using Clock = std::chrono::steady_clock;
std::mutex inputLock, frameLock;
std::condition_variable inputChanged;
struct KeyRequest { KBD_KEYS key; unsigned ms; bool action; };
std::deque<KeyRequest> input;
std::mutex traceLock;
std::deque<std::string> keyTrace;
std::array<bool, KBD_LAST> held{};
std::array<Bitu, KBD_LAST> releaseAt{}, nextPress{};
KBD_KEYS desiredDirection = KBD_NONE, liveDirection = KBD_NONE;
std::atomic<Uint32> lastLoop{0}, lastVideo{0};
std::atomic<unsigned> framesWritten{0}, keysSent{0}, inputDrops{0}, timerHandlers{0};
std::atomic<bool> waiting{false};
std::atomic<bool> stopping{false}, suspended{false}, flush{false};
std::vector<jint> backBuffer, frame;
int frameWidth, frameHeight, width, height, generation;
constexpr KBD_KEYS keyMap[] = {KBD_NONE, KBD_left, KBD_right, KBD_up, KBD_down,
    KBD_space, KBD_leftalt, KBD_enter, KBD_esc, KBD_rightalt, KBD_leftctrl};
constexpr KBD_KEYS letters[] = {KBD_a, KBD_b, KBD_c, KBD_d, KBD_e, KBD_f, KBD_g, KBD_h,
    KBD_i, KBD_j, KBD_k, KBD_l, KBD_m, KBD_n, KBD_o, KBD_p, KBD_q, KBD_r, KBD_s, KBD_t,
    KBD_u, KBD_v, KBD_w, KBD_x, KBD_y, KBD_z};
constexpr KBD_KEYS digits[] = {KBD_0, KBD_1, KBD_2, KBD_3, KBD_4, KBD_5,
    KBD_6, KBD_7, KBD_8, KBD_9};

const char *keyName(KBD_KEYS key) {
    switch (key) {
        case KBD_leftalt: return "LALT";
        case KBD_rightalt: return "RALT";
        case KBD_leftctrl: return "LCTRL";
        case KBD_space: return "SPACE";
        case KBD_enter: return "ENTER";
        default: return nullptr;
    }
}

void traceKey(const char *format, ...) {
    char entry[128];
    va_list args;
    va_start(args, format);
    vsnprintf(entry, sizeof(entry), format, args);
    va_end(args);
    const std::lock_guard lock(traceLock);
    if (keyTrace.size() == 256) keyTrace.pop_front();
    keyTrace.emplace_back(entry);
}

void pushKey(KBD_KEYS key, bool down, bool repeat = true) {
    if (held[key] != down) {
        sendDosKey(key, down, repeat);
        if (auto name = keyName(key))
            traceKey("DOS tick=%llu send %s %s move=%d",
                static_cast<unsigned long long>(PIC_Ticks), name, down ? "down" : "up",
                static_cast<int>(liveDirection));
        held[key] = down;
        ++keysSent;
    }
}

bool movement(KBD_KEYS key) {
    return key == KBD_left || key == KBD_right || key == KBD_up || key == KBD_down;
}

void serviceKeys() {
    const Bitu now = PIC_Ticks;
    if (flush.load()) {
        // A menu/pause/cancel must release every key before accepting another make.
        for (int key = 1; key < KBD_LAST; ++key) {
            if (!held[key]) continue;
            if (!dosKeyboardHasRoom()) return;
            pushKey(static_cast<KBD_KEYS>(key), false);
        }
        liveDirection = KBD_NONE;
        releaseAt.fill(0);
        nextPress.fill(0);
        flush = false;
    }
    for (int key = 1; key < KBD_LAST; ++key) {
        if (!releaseAt[key] || now < releaseAt[key]) continue;
        if (!dosKeyboardHasRoom()) return;
        pushKey(static_cast<KBD_KEYS>(key), false);
        releaseAt[key] = 0;
        nextPress[key] = now + 16;
    }
    if (liveDirection != desiredDirection) {
        if (!dosKeyboardHasRoom()) return;
        if (liveDirection != KBD_NONE) pushKey(liveDirection, false);
        liveDirection = desiredDirection;
        if (liveDirection != KBD_NONE) pushKey(liveDirection, true);
    }

    // A repeat waiting for its break must not block the other action.
    std::array<bool, KBD_LAST> deferred{};
    bool textDeferred = false;
    for (auto it = input.begin(); it != input.end() && dosKeyboardHasRoom();) {
        const auto [key, ms, gameAction] = *it;
        if (held[key] || now < nextPress[key] || deferred[key] || (!gameAction && textDeferred)) {
            deferred[key] = true;
            textDeferred |= !gameAction;
            ++it;
            continue;
        }
        pushKey(key, true, false);
        releaseAt[key] = now + ms;
        it = input.erase(it);
    }
}

void closeDosFiles() {
    for (auto &file : Files) {
        if (!file) continue;
        if (file->IsOpen()) {
            file->refCtr = 1;
            file->Close();
        }
        delete file;
        file = nullptr;
    }
    for (auto &device : Devices) {
        delete device;
        device = nullptr;
    }
}

void enqueue(KBD_KEYS key, bool down, unsigned ms = 45, bool action = false) {
    const std::lock_guard lock(inputLock);
    if (suspended || stopping) {
        if (action) traceKey("JNI reject suspended=%d stopping=%d", suspended.load(), stopping.load());
        return;
    }
    if (movement(key)) {
        if (down) desiredDirection = key;
        else if (desiredDirection == key) desiredDirection = KBD_NONE;
    } else if (down) {
        if (input.size() < 128) input.push_back({key, ms, action || key == KBD_space || key == KBD_leftalt});
        else {
            ++inputDrops;
            if (action) traceKey("JNI reject full queue");
        }
    }
}

void configure(Config &config, const std::string &game) {
    config.GetSection("dosbox")->HandleInputline("memsize=16");
    config.GetSection("cpu")->HandleInputline("core=normal");
    config.GetSection("midi")->HandleInputline("mididevice=none");
    config.GetSection("render")->HandleInputline("scaler=none");
    config.GetSection("render")->HandleInputline("aspect=false");
    config.GetSection("joystick")->HandleInputline("joysticktype=none");
    for (int i = 1; i <= 4; ++i)
        config.GetSection("serial")->HandleInputline("serial" + std::to_string(i) + "=disabled");
    auto startup = config.GetSection("autoexec");
    startup->HandleInputline("@echo off");
    startup->HandleInputline("mount c -freesize 1000 \"" + game + "\"");
    startup->HandleInputline("c:");
    startup->HandleInputline("dyna.exe");
    startup->HandleInputline("exit");
}
}

void traceDosPortRead(Bitu tick, unsigned scan, bool extended) {
    switch (scan & 0x7f) {
        case 0x38: case 0x1d: case 0x39: case 0x1c:
            traceKey("DOS tick=%llu read 60h %s%02X",
                static_cast<unsigned long long>(tick), extended ? "E0 " : "", scan);
            break;
    }
}

void GFX_Events() {
    if (stopping) throw StopSession{};
    lastLoop = SDL_GetTicks();
    if (suspended) {
        SDL_PauseAudio(1);
        std::unique_lock lock(inputLock);
        waiting = true;
        inputChanged.wait(lock, [] { return stopping || !suspended; });
        waiting = false;
        if (stopping) throw StopSession{};
        lock.unlock();
        SDL_PauseAudio(0);
    }
    drainDosAudio();
    const std::lock_guard lock(inputLock);
    if (!suspended) serviceKeys();
}

Bitu GFX_GetBestMode(Bitu flags) {
    return flags & (GFX_CAN_32 | GFX_RGBONLY) ? GFX_CAN_32 : 0;
}

Bitu GFX_GetRGB(Bit8u red, Bit8u green, Bit8u blue) {
    return 0xff000000u | (red << 16) | (green << 8) | blue;
}

Bitu GFX_SetSize(Bitu w, Bitu h, Bitu, double, double, GFX_CallBack_t) {
    width = static_cast<int>(w);
    height = static_cast<int>(h);
    backBuffer.assign(w * h, 0xff000000);
    return GFX_CAN_32;
}

bool GFX_StartUpdate(Bit8u *&pixels, Bitu &pitch) {
    if (backBuffer.empty()) return false;
    pixels = reinterpret_cast<Bit8u *>(backBuffer.data());
    pitch = width * sizeof(jint);
    return true;
}

void GFX_EndUpdate(const Bit16u *changedLines) {
    if (!changedLines) return;
    const std::lock_guard lock(frameLock);
    frame = backBuffer;
    frameWidth = width;
    frameHeight = height;
    ++generation;
    lastVideo = SDL_GetTicks();
    ++framesWritten;
}

void GFX_SetShader(const char *) {}
void GFX_SetPalette(Bitu, Bitu, GFX_PalEntry *) {}
void GFX_SetTitle(Bit32s, int, bool) {}
void GFX_ShowMsg(const char *format, ...) {
    va_list args;
    va_start(args, format);
    __android_log_vprint(ANDROID_LOG_INFO, "DynaDOS", format, args);
    va_end(args);
}

void MAPPER_AddHandler(MAPPER_Handler *, MapKeys, Bitu, const char *, const char *) {}
void MAPPER_Run(bool) {}
void MAPPER_UpdateJoysticks() {}
bool autofire = false;
void Mouse_AutoLock(bool) {}
void restart_program(std::vector<std::string> &) { throw StopSession{}; }

#define JNI_DYNA(name) Java_com_martinchyla13_dynablaster_NativeDos_##name

extern "C" JNIEXPORT void JNICALL JNI_DYNA(prepare)(JNIEnv *, jclass) {
    const std::scoped_lock lock(inputLock, frameLock);
    input.clear();
    held.fill(false);
    releaseAt.fill(0);
    nextPress.fill(0);
    desiredDirection = liveDirection = KBD_NONE;
    lastLoop = lastVideo = SDL_GetTicks();
    framesWritten = keysSent = inputDrops = timerHandlers = 0;
    waiting = false;
#ifndef NDEBUG
    suppressAudioOutputForTest(false);
#endif
    frame.clear();
    frameWidth = frameHeight = 0;
    stopping = false;
    suspended = false;
    flush = false;
}

extern "C" JNIEXPORT jstring JNICALL JNI_DYNA(run)(JNIEnv *env, jclass, jstring path) {
    const char *chars = env->GetStringUTFChars(path, nullptr);
    if (!chars) return nullptr;
    std::string game(chars);
    env->ReleaseStringUTFChars(path, chars);
    const char *argv[] = {"dyna", nullptr};
    CommandLine cmd(1, argv);
    struct TickCleanup {
        ~TickCleanup() { clearDosTimerHandlers(); }
    } tickCleanup;
    Config config(&cmd);
    control = &config;
    const char *error = nullptr;
    try {
        // The DOSBox desktop frontend normally restarts the whole process.
        // Reset cached VGA timings so the new PIC schedules its first frame.
        vga = {};
        render = {};
        DOSBOX_Init();
        configure(config, game);
        config.Init();
        installDosKeyboardTrace();
        timerHandlers = dosTimerHandlerCount();
        config.StartUp();
    } catch (const StopSession &) {
    } catch (const char *message) {
        error = message;
        GFX_ShowMsg("DOSBox: %s", error);
    } catch (int) {
        // DOSBox uses an integer exception for a normal DOS shell exit.
    } catch (...) {
        error = "Neznámá chyba DOSBoxu";
    }
    closeAudio();
    clearDosShell();
    closeDosFiles();
    clearDosPrograms();
    clearDosVirtualDrive();
    stopping = true;
    return error ? env->NewStringUTF(error) : nullptr;
}

extern "C" JNIEXPORT void JNICALL JNI_DYNA(stop)(JNIEnv *, jclass) {
    const std::lock_guard lock(inputLock);
    stopping = true;
    inputChanged.notify_all();
}

extern "C" JNIEXPORT void JNICALL JNI_DYNA(release)(JNIEnv *, jclass) {
    const std::lock_guard lock(inputLock);
    input.clear();
    desiredDirection = KBD_NONE;
    flush = true;
}

extern "C" JNIEXPORT void JNICALL JNI_DYNA(pause)(JNIEnv *, jclass, jboolean pause) {
    const std::lock_guard lock(inputLock);
    if (pause) {
        input.clear();
        desiredDirection = KBD_NONE;
        flush = true;
    }
    suspended = pause;
    inputChanged.notify_all();
}

extern "C" JNIEXPORT void JNICALL JNI_DYNA(key)(JNIEnv *, jclass, jint code, jboolean down) {
    if (code > 0 && code < static_cast<int>(std::size(keyMap))) enqueue(keyMap[code], down, code == 6 ? 200 : code == 5 ? 100 : 45);
}

extern "C" JNIEXPORT void JNICALL JNI_DYNA(character)(JNIEnv *, jclass, jchar c) {
    if (c >= 'A' && c <= 'Z') enqueue(letters[c - 'A'], true);
    if (c >= '0' && c <= '9') enqueue(digits[c - '0'], true);
}

extern "C" JNIEXPORT jint JNICALL JNI_DYNA(direction)(JNIEnv *, jclass, jfloat x, jfloat y,
        jfloat deadZone, jfloat gain, jint previous) {
    return DynaDirectionForOffset({x, y}, deadZone, gain, static_cast<DynaDirection>(previous));
}

extern "C" JNIEXPORT jint JNICALL JNI_DYNA(frame)(JNIEnv *env, jclass, jint oldGeneration,
        jintArray dimensions, jintArray pixels) {
    const std::unique_lock lock(frameLock, std::try_to_lock);
    if (!lock.owns_lock() || frame.empty() || oldGeneration == generation) return oldGeneration;
    jint size[] = {frameWidth, frameHeight};
    env->SetIntArrayRegion(dimensions, 0, 2, size);
    if (env->GetArrayLength(pixels) < static_cast<jsize>(frame.size())) return oldGeneration;
    env->SetIntArrayRegion(pixels, 0, frame.size(), frame.data());
    return generation;
}

extern "C" JNIEXPORT void JNICALL JNI_DYNA(volume)(JNIEnv *, jclass, jfloat gain) {
    setAudioVolume(gain);
}

extern "C" JNIEXPORT jboolean JNICALL JNI_DYNA(audioReady)(JNIEnv *, jclass) {
    return audioActive() && audioHasSignal();
}


extern "C" JNIEXPORT jstring JNICALL JNI_DYNA(diagnostics)(JNIEnv *env, jclass) {
    const Uint32 now = SDL_GetTicks();
    unsigned callbacks, drops, underruns;
    audioDiagnostics(callbacks, drops, underruns);
    char buffer[256];
    snprintf(buffer, sizeof(buffer),
        "DOS age=%ums VGA age=%ums frames=%u keys=%u inputDrops=%u timers=%u pauseRequested=%d waiting=%d "
        "audioActive=%d callbacks=%u pcmDrops=%u underruns=%u",
        now - lastLoop.load(), now - lastVideo.load(), framesWritten.load(),
        keysSent.load(), inputDrops.load(), timerHandlers.load(), suspended.load(), waiting.load(),
        audioActive(), callbacks, drops, underruns);
    return env->NewStringUTF(buffer);
}


#ifndef NDEBUG
extern "C" JNIEXPORT void JNICALL JNI_DYNA(suppressAudioOutputForTest)(JNIEnv *, jclass,
        jboolean suppress) {
    suppressAudioOutputForTest(suppress);
}
#endif


extern "C" JNIEXPORT void JNICALL JNI_DYNA(actionPulse)(JNIEnv *, jclass,
        jint code, jint ms, jint source, jboolean down) {
    if (code <= 0 || code >= static_cast<int>(std::size(keyMap))) return;
    const auto key = keyMap[code];
    const auto name = keyName(key);
    if (!name) return;
    traceKey("UI ms=%u source=%d %s %s pulse=%dms",
        SDL_GetTicks(), source, name, down ? "down" : "up", ms);
    if (down) enqueue(key, true, std::clamp(ms, 100, 500), true);
}

extern "C" JNIEXPORT jstring JNICALL JNI_DYNA(inputTrace)(JNIEnv *env, jclass) {
    std::string contents;
    {
        const std::lock_guard lock(traceLock);
        for (const auto &entry : keyTrace) contents += entry + "\n";
    }
    return env->NewStringUTF(contents.c_str());
}
