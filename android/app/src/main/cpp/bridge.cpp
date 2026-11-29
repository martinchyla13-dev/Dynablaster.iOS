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
#include "DynaControlGeometry.h"
#include "platform.h"
void clearDosShell();
void clearDosPrograms();
void clearDosVirtualDrive();

namespace {
struct StopSession {};
struct KeyEvent { KBD_KEYS key; bool down; };
using Clock = std::chrono::steady_clock;
std::mutex inputLock, frameLock;
std::condition_variable inputChanged;
std::deque<KeyEvent> input;
std::array<bool, KBD_LAST> held{};
std::array<Clock::time_point, KBD_LAST> releaseAt{};
std::atomic<bool> stopping{false}, suspended{false}, flush{false};
std::vector<jint> backBuffer, frame;
int frameWidth, frameHeight, width, height, generation;
constexpr KBD_KEYS keyMap[] = {KBD_NONE, KBD_left, KBD_right, KBD_up, KBD_down,
    KBD_space, KBD_leftalt, KBD_enter, KBD_esc};
constexpr KBD_KEYS letters[] = {KBD_a, KBD_b, KBD_c, KBD_d, KBD_e, KBD_f, KBD_g, KBD_h,
    KBD_i, KBD_j, KBD_k, KBD_l, KBD_m, KBD_n, KBD_o, KBD_p, KBD_q, KBD_r, KBD_s, KBD_t,
    KBD_u, KBD_v, KBD_w, KBD_x, KBD_y, KBD_z};
constexpr KBD_KEYS digits[] = {KBD_0, KBD_1, KBD_2, KBD_3, KBD_4, KBD_5,
    KBD_6, KBD_7, KBD_8, KBD_9};

void pushKey(KBD_KEYS key, bool down) {
    if (held[key] != down) {
        KEYBOARD_AddKey(key, down);
        held[key] = down;
    }
}

void clearKeys() {
    releaseAt.fill({});
    for (int key = 1; key < KBD_LAST; ++key) pushKey(static_cast<KBD_KEYS>(key), false);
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

void enqueue(KBD_KEYS key, bool down) {
    const std::lock_guard lock(inputLock);
    if (!suspended && !stopping) input.push_back({key, down});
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

void GFX_Events() {
    if (stopping) throw StopSession{};
    std::unique_lock lock(inputLock);
    if (flush.exchange(false)) clearKeys();
    if (suspended) {
        SDL_PauseAudio(1);
        inputChanged.wait(lock, [] { return stopping || !suspended; });
        if (stopping) throw StopSession{};
        SDL_PauseAudio(0);
    }
    const auto now = Clock::now();
    for (int key = 1; key < KBD_LAST; ++key) {
        if (releaseAt[key] != Clock::time_point{} && now >= releaseAt[key]) {
            releaseAt[key] = {};
            pushKey(static_cast<KBD_KEYS>(key), false);
        }
    }
    while (!input.empty()) {
        auto [key, down] = input.front();
        const bool pulse = key != KBD_left && key != KBD_right && key != KBD_up && key != KBD_down;
        if (pulse && down && held[key]) break;
        input.pop_front();
        if (pulse) {
            if (down) {
                pushKey(key, true);
                releaseAt[key] = now + std::chrono::milliseconds(45);
            }
        } else {
            pushKey(key, down);
        }
    }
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
    releaseAt.fill({});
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
    flush = true;
}

extern "C" JNIEXPORT void JNICALL JNI_DYNA(pause)(JNIEnv *, jclass, jboolean pause) {
    const std::lock_guard lock(inputLock);
    if (pause) {
        input.clear();
        flush = true;
    }
    suspended = pause;
    inputChanged.notify_all();
}

extern "C" JNIEXPORT void JNICALL JNI_DYNA(key)(JNIEnv *, jclass, jint code, jboolean down) {
    if (code > 0 && code < static_cast<int>(std::size(keyMap))) enqueue(keyMap[code], down);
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
    const std::lock_guard lock(frameLock);
    if (frame.empty() || oldGeneration == generation) return oldGeneration;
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
