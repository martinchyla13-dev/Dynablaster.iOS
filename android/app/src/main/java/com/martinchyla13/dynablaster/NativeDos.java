package com.martinchyla13.dynablaster;

final class NativeDos {
    static { System.loadLibrary("dyna"); }
    static native void prepare();
    static native String run(String path);
    static native void stop();
    static native void pause(boolean value);
    static native void release();
    static native void key(int code, boolean down);
    static native void character(char value);
    static native int direction(float x, float y, float deadZone, float gain, int previous);
    static native int frame(int generation, int[] dimensions, int[] pixels);
    static native void volume(float value);
    static native boolean audioReady();
    static native String diagnostics();
    static native void actionPulse(int code, int ms, int source, boolean down);
    static native String inputTrace();
    static native void suppressAudioOutputForTest(boolean suppress);

    private NativeDos() {}
}
