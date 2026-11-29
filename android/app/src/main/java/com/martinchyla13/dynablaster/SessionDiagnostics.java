package com.martinchyla13.dynablaster;

import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.util.Log;
import java.util.concurrent.Executors;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;

final class SessionDiagnostics {
    private final Handler main = new Handler(Looper.getMainLooper());
    private final AtomicBoolean pending = new AtomicBoolean();
    private volatile long uiBeat = SystemClock.elapsedRealtime();
    private volatile long displayBeat = uiBeat;
    private final ScheduledExecutorService worker = Executors.newSingleThreadScheduledExecutor(task -> {
        Thread thread = new Thread(task, "Dyna diagnostics");
        thread.setDaemon(true);
        return thread;
    });

    void start() {
        worker.scheduleAtFixedRate(() -> {
            if (pending.compareAndSet(false, true)) {
                main.post(() -> {
                    uiBeat = SystemClock.elapsedRealtime();
                    pending.set(false);
                });
            }
            long now = SystemClock.elapsedRealtime();
            Log.i("DynaHealth", "UI age=" + (now - uiBeat) + "ms display age=" +
                (now - displayBeat) + "ms " + NativeDos.diagnostics() +
                " nativeHeap=" + android.os.Debug.getNativeHeapAllocatedSize());
        }, 1, 10, TimeUnit.SECONDS);
    }

    void framePresented() { displayBeat = SystemClock.elapsedRealtime(); }
    void stop() { worker.shutdownNow(); }
}
