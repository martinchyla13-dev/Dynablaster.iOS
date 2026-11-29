package com.martinchyla13.dynablaster;

import android.app.Activity;
import android.app.Instrumentation;
import android.content.Intent;
import android.net.Uri;
import android.os.Bundle;
import android.os.SystemClock;
import android.view.InputDevice;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import android.widget.TextView;
import java.util.function.BooleanSupplier;

public final class DosSmoke extends Instrumentation {
    private static final String FIXTURE = "content://com.martinchyla13.dynablaster.test.fixture";
    private final int[] dimensions = new int[2], pixels = new int[720 * 480];
    private final Bundle result = new Bundle();
    private MainActivity activity;
    private int generation = -1;
    private long down;
    private long stressMs;
    private int timers;
    private static final int[] ALT_COUNTS = {0xff5555, 0xff55ff, 0xffff55, 0xffffff};

    @Override public void onCreate(Bundle args) {
        super.onCreate(args);
        stressMs = Long.parseLong(args.getString("stressMs", "0"));
        start();
    }

    @Override public void onStart() {
        try {
            startActivity();
            await("Úvod bez hry", () -> onUi(() -> findText(activity.getWindow().getDecorView(), "Importovat ZIP")));
            report("launchWithoutGame");
            importFixture("/tree/root", true);
            assertDemo();
            assertControls();
            report("folderGraphicsAudioAndMultiTouch");

            runOnMainSync(activity::finish);
            await("Ukončení aktivity", () -> onUi(activity::isDestroyed));
            startActivity();
            assertDemo();
            report("automaticLaunchAndInputReset");

            runOnMainSync(activity::finish);
            await("Ukončení aktivity", () -> onUi(activity::isDestroyed));
            new java.io.File(getTargetContext().getFilesDir(), "game/DYNA.EXE").delete();
            new java.io.File(getTargetContext().getFilesDir(), "game").delete();
            startActivity();
            await("Úvod po odstranění testovací hry", () ->
                onUi(() -> findText(activity.getWindow().getDecorView(), "Importovat ZIP")));
            importFixture("/game.zip", false);
            assertDemo();
            assertControls();
            report("zipGraphicsAudioAndMultiTouch");
            if (stressMs > 0) {
                verifyAudioDetach();
                report("audioDetachAndReconnect");
                stress();
            }

            verifyDetonatorDurations();
            report("detonatorDurationsGuestPort60");
            verifyDosKeyboard();
            report("virtualDosKeyboardGuestPort60");
            verifyBombPhoto();
            report("bombPhotoTransparentCropAndPersistence");
            report("bombPhotoFieldVariantsAndPersistence");
            report("tapCalibrationAndColorTolerance");
            result.putString("stream", "\nDyna Blaster Android smoke test: PASS\n");
            finish(Activity.RESULT_OK, result);
        } catch (Throwable error) {
            result.putString("stream", "\nDyna Blaster Android smoke test: FAIL\n" +
                android.util.Log.getStackTraceString(error));
            finish(Activity.RESULT_CANCELED, result);
        }
    }

    private void report(String name) {
        result.putString(name, "PASS");
        android.util.Log.i("DynaSmoke", name + " PASS");
    }

    private void startActivity() {
        generation = -1;
        Intent intent = new Intent(getTargetContext(), MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        activity = (MainActivity) startActivitySync(intent);
    }

    private void importFixture(String path, boolean tree) {
        runOnMainSync(() -> activity.importGame(Uri.parse(FIXTURE + path), tree));
    }

    private void assertDemo() throws Exception {
        await("VGA 320×200 a modré pozadí", () -> color(.05f) == 0x5555ff);
        await("PCM vzorky PC speakeru v AAudio", NativeDos::audioReady);
        await("Výchozí pruh počítadla bez stisku kláves", () -> color(.55f) == 0xff55ff);
        String health = NativeDos.diagnostics();
        java.util.regex.Matcher match = java.util.regex.Pattern.compile("timers=([0-9]+)").matcher(health);
        require(match.find(), "V diagnostice chybí počet obsluh časovače.");
        int currentTimers = Integer.parseInt(match.group(1));
        require(currentTimers > 0, "Chybí obsluhy DOS časovače.");
        if (timers == 0) timers = currentTimers;
        require(currentTimers == timers, "Při restartu se změnil počet obsluh časovače: " + health);
    }

    private float[] controlPoints() {
        final float[] points = new float[8];
        runOnMainSync(() -> {
            GameView view = findGame(activity.getWindow().getDecorView());
            int[] position = new int[2];
            view.getLocationInWindow(position);
            float width = view.getWidth(), height = view.getHeight();
            float dp = view.getResources().getDisplayMetrics().density;
            points[0] = position[0] + width * .23f;
            points[1] = position[1] + height * .50f;
            points[2] = position[0] + width * .60f;
            points[3] = points[1];
            points[4] = position[0] + width - dp * 38;
            points[5] = position[1] + height - dp * 38;
            points[6] = position[0] + width - dp * 34;
            points[7] = position[1] + dp * 34 + .77f * (height - dp * 68);
        });
        return points;
    }

    private void assertControls() throws Exception {
        final float[] points = controlPoints();
        await("Hra přijímá dotyk", () -> onUi(activity::canTouch));
        down = SystemClock.uptimeMillis();
        touch(MotionEvent.ACTION_DOWN, points[0], points[1]);
        touch(MotionEvent.ACTION_MOVE, points[2], points[3]);
        await("Pohyb vpravo i za hranicí páčky", () -> color(.15f) == 0x55ff55);
        String beforeBomb = NativeDos.inputTrace();
        touch(MotionEvent.ACTION_POINTER_DOWN | (1 << MotionEvent.ACTION_POINTER_INDEX_SHIFT),
              points[2], points[3], points[4], points[5]);
        assertPortPulse(beforeBomb, "39", "B9", 100);
        await("Pohyb a bomba současně", () ->
            color(.15f) == 0x55ff55 && color(.35f) == 0xff5555 && color(.55f) == 0xffff55);
        SystemClock.sleep(700);
        require(color(.55f) == 0xffff55, "Držení tlačítka vytvořilo další stisk mezerníku.");
        String beforeDetonate = NativeDos.inputTrace();
        touch(MotionEvent.ACTION_POINTER_DOWN | (2 << MotionEvent.ACTION_POINTER_INDEX_SHIFT),
              points[2], points[3], points[4], points[5], points[6], points[7]);
        assertPortPulse(beforeDetonate, "1D", "9D", 200);
        await("Ctrl 0x1d při držené šipce a tlačítku Bomba", () -> color(.85f) == ALT_COUNTS[1]);
        await("Ctrl 0x9d po pulzu", () -> color(.65f) == 0x5555ff);
        SystemClock.sleep(650);
        require(color(.85f) == ALT_COUNTS[1], "Dlouhý dotyk zopakoval Ctrl.");
        touch(MotionEvent.ACTION_POINTER_UP | (2 << MotionEvent.ACTION_POINTER_INDEX_SHIFT),
              points[2], points[3], points[4], points[5], points[6], points[7]);
        touch(MotionEvent.ACTION_POINTER_UP, points[2], points[3], points[4], points[5]);
        await("Uvolnění směrové klávesy", () -> color(.15f) == 0x5555ff);
        touch(MotionEvent.ACTION_UP, 1, points[4], points[5]);
    }

    private void verifyDetonatorDurations() throws Exception {
        var prefs = activity.getSharedPreferences("ovladani", 0);
        float[] p = controlPoints();
        int[] durations = {100, 200, 500};
        down = SystemClock.uptimeMillis();
        touch(MotionEvent.ACTION_DOWN, p[0], p[1]);
        touch(MotionEvent.ACTION_MOVE, p[2], p[3]);
        await("Směr při diagnostice odpalu", () -> color(.15f) == 0x55ff55);
        for (int i = 0; i < durations.length; i++) {
            prefs.edit().putInt("detonatePulse", i).apply();
            verifyDetonatorTap(p, "1D", "9D", durations[i]);
            require(color(.15f) == 0x55ff55, "Odpálit přerušilo držený směr.");
        }
        prefs.edit().putInt("detonateKey", 1).putInt("detonatePulse", 0).apply();
        verifyDetonatorTap(p, "E0 38", "E0 B8", 100);
        prefs.edit().remove("detonateKey").remove("detonatePulse").apply();
        touch(MotionEvent.ACTION_UP, p[2], p[3]);
        await("Uvolnění směru po diagnostice odpalu", () -> color(.15f) == 0x5555ff);
    }

    private void verifyDetonatorTap(float[] p, String make, String release, int ms) {
        String traceBefore = NativeDos.inputTrace();
        touch(MotionEvent.ACTION_POINTER_DOWN | (1 << MotionEvent.ACTION_POINTER_INDEX_SHIFT),
            p[2], p[3], p[6], p[7]);
        touch(MotionEvent.ACTION_POINTER_UP | (1 << MotionEvent.ACTION_POINTER_INDEX_SHIFT),
            p[2], p[3], p[6], p[7]);
        assertPortPulse(traceBefore, make, release, ms);
    }

    private void verifyDosKeyboard() {
        runOnMainSync(activity::onBackPressed);
        runOnMainSync(() -> click(activity.getWindow().getDecorView(), "Nastavení"));
        await("Nastavení DOS klávesnice", this::enableDosKeyboard);
        await("Hra má fokus s DOS klávesnicí", () -> onUi(activity::canTouch));
        String[][] keys = {{"L Alt", "38", "B8"}, {"P Alt", "E0 38", "E0 B8"},
            {"Mezera", "39", "B9"}, {"Enter", "1C", "9C"}, {"Ctrl", "1D", "9D"}};
        for (String[] key : keys) {
            String before = NativeDos.inputTrace();
            runOnMainSync(() -> click(activity.getWindow().getDecorView(), key[0]));
            assertPortPulse(before, key[1], key[2], 200);
        }
        runOnMainSync(() -> click(activity.getWindow().getDecorView(), "×"));
    }

    private void verifyBombPhoto() throws Exception {
        BombPhoto store = new BombPhoto(getTargetContext());
        runOnMainSync(() -> activity.onActivityResult(4, Activity.RESULT_OK,
            new Intent().setData(Uri.parse(FIXTURE + "/bomb-fixture.png"))));
        await("Kruhový ořez fotografie", () -> clickActiveWindow("Uložit"));
        await("Lokální PNG", () -> store.load() != null);
        android.graphics.Bitmap saved = store.load();
        require(saved != null && saved.getWidth() == 256 && saved.getHeight() == 256, "Velikost ořezu");
        require(saved.getPixel(0, 0) == android.graphics.Color.TRANSPARENT, "Průhledný roh PNG");
        require(saved.getPixel(128, 128) == 0xffcc2288, "Střed fotografie");
        await("Náhled po uložení", () -> clickActiveWindow("Hotovo"));
        await("Návrat do hry se vzhledem bomby", () -> onUi(activity::canTouch));
        assertBombPhotoDrawn();
        android.graphics.Bitmap[] raw = new android.graphics.Bitmap[1];
        await("Snímek pro vzorek bomby", () -> onUi(() -> {
            raw[0] = findGame(activity.getWindow().getDecorView()).captureRawFrame();
            return raw[0] != null && raw[0].getPixel(39, 7) == 0xffff5555;
        }));
        BombSprites samples = new BombSprites(getTargetContext());
        BombTileSelection[] selections = new BombTileSelection[2];
        runOnMainSync(() -> {
            selections[0] = selectFixtureTile(raw[0], 32);
            selections[1] = selectFixtureTile(raw[0], 64);
        });
        for (BombTileSelection selected : selections) samples.add(raw[0], selected.bomb, selected.empty);
        int[] near = new int[320 * 200];
        raw[0].getPixels(near, 0, 320, 0, 0, 320, 200);
        near[7 * 320 + 39] = 0xfffd5753;
        android.graphics.Rect[] matched = {new android.graphics.Rect(), new android.graphics.Rect(),
            new android.graphics.Rect()};
        require(samples.replace(near, 320, 200, matched) == 2,
            "Malá barevná odchylka se má přijmout, podobný cizí objekt zůstat.");
        require(near[7 * 320 + 39] == 0xff5555ff, "Tolerovaná bomba se má překreslit.");
        activity.getSharedPreferences("ovladani", 0).edit().putBoolean("useBombInGame", true).commit();
        runOnMainSync(() -> findGame(activity.getWindow().getDecorView()).setFieldBombPhoto(saved, samples));
        assertFieldPhotoDrawn();
        runOnMainSync(activity::finish);
        await("Ukončení aktivity po uložení vzhledu", () -> onUi(activity::isDestroyed));
        startActivity();
        await("Hra přijímá dotyk po obnovení vzhledu", () -> onUi(activity::canTouch));
        assertBombPhotoDrawn();
        assertFieldPhotoDrawn();
    }

    private BombTileSelection selectFixtureTile(android.graphics.Bitmap frame, int left) {
        BombTileSelection selector = new BombTileSelection(activity, frame, null, () -> {});
        int width = frame.getWidth(), height = frame.getHeight();
        selector.layout(0, 0, width, height);
        selector.draw(new android.graphics.Canvas(android.graphics.Bitmap.createBitmap(
            width, height, android.graphics.Bitmap.Config.ARGB_8888)));
        sendTileTouch(selector, MotionEvent.ACTION_DOWN, left + 10, 7);
        sendTileTouch(selector, MotionEvent.ACTION_UP, left + 10, 7);
        sendTileTouch(selector, MotionEvent.ACTION_DOWN, 22, 9);
        sendTileTouch(selector, MotionEvent.ACTION_UP, 22, 9);
        require(selector.bomb.equals(new android.graphics.Rect(left, 0, left + 16, 16)),
            "Přibližné klepnutí nezarovnalo políčko s bombou.");
        require(selector.empty.equals(new android.graphics.Rect(16, 0, 32, 16)),
            "Přibližné klepnutí nezarovnalo prázdné políčko.");
        return selector;
    }

    private static void sendTileTouch(BombTileSelection selector, int action, int x, int y) {
        long now = SystemClock.uptimeMillis();
        MotionEvent event = MotionEvent.obtain(now, now, action, x, y, 0);
        selector.onTouchEvent(event);
        event.recycle();
    }

    private void assertFieldPhotoDrawn() {
        await("Fotografie na dvou kalibrovaných stavech bomby", () -> onUi(() -> {
            GameView view = findGame(activity.getWindow().getDecorView());
            var screenshot = android.graphics.Bitmap.createBitmap(view.getWidth(), view.getHeight(),
                android.graphics.Bitmap.Config.ARGB_8888);
            view.draw(new android.graphics.Canvas(screenshot));
            int y = view.getHeight() * 8 / 200;
            int first = screenshot.getPixel(view.getWidth() * 40 / 320, y);
            int second = screenshot.getPixel(view.getWidth() * 72 / 320, y);
            int similar = screenshot.getPixel(view.getWidth() * 104 / 320, y);
            return first == 0xffcc2288 && second == 0xffcc2288 && similar == 0xffff5555;
        }));
    }

    private void assertBombPhotoDrawn() {
        float[] points = controlPoints();
        runOnMainSync(() -> {
            GameView view = findGame(activity.getWindow().getDecorView());
            int[] location = new int[2];
            view.getLocationInWindow(location);
            android.graphics.Bitmap screenshot = android.graphics.Bitmap.createBitmap(
                view.getWidth(), view.getHeight(), android.graphics.Bitmap.Config.ARGB_8888);
            view.draw(new android.graphics.Canvas(screenshot));
            int x = Math.round(points[4] - location[0]);
            int y = Math.round(points[5] - location[1]);
            int decorated = screenshot.getPixel(x, y);
            var prefs = activity.getSharedPreferences("ovladani", 0);
            float alpha = prefs.getFloat("bombAlpha", .35f);
            prefs.edit().putFloat("bombAlpha", 0).commit();
            view.draw(new android.graphics.Canvas(screenshot));
            int bare = screenshot.getPixel(x, y);
            prefs.edit().putFloat("bombAlpha", alpha).apply();
            require(decorated != bare, "Fotografie chybí na tlačítku.");
            int expectedRed = Math.round((bare >> 16 & 255) * (1 - alpha) + 204 * alpha);
            int expectedGreen = Math.round((bare >> 8 & 255) * (1 - alpha) + 34 * alpha);
            require(Math.abs((decorated >> 16 & 255) - expectedRed) <= 2 &&
                Math.abs((decorated >> 8 & 255) - expectedGreen) <= 2,
                "Fotografie nedodržela uloženou průhlednost tlačítka.");
        });
    }

    private boolean enableDosKeyboard() { return clickActiveWindow("Zobrazit DOS klávesnici"); }

    private boolean clickActiveWindow(String label) {
        var root = getUiAutomation().getRootInActiveWindow();
        if (root == null) return false;
        for (var node : root.findAccessibilityNodeInfosByText(label)) {
            if (node.getText() != null && label.equalsIgnoreCase(node.getText().toString()))
                return node.performAction(android.view.accessibility.AccessibilityNodeInfo.ACTION_CLICK);
        }
        return false;
    }

    private static void assertPortPulse(String before, String make, String release, int ms) {
        var pattern = java.util.regex.Pattern.compile(
            "DOS tick=(\\d+) read 60h " + make + "\n[\\s\\S]*?DOS tick=(\\d+) read 60h " + release + "\n");
        await("DOS port 60h: " + make + " / " + release + " / " + ms + " ms", () -> {
            String trace = NativeDos.inputTrace();
            if (!trace.startsWith(before)) return false;
            var match = pattern.matcher(trace.substring(before.length()));
            if (!match.find()) return false;
            long duration = Long.parseLong(match.group(2)) - Long.parseLong(match.group(1));
            require(Math.abs(duration - ms) <= 3, "Na DOS portu byl stisk " + duration + " ms.");
            android.util.Log.i("DynaSmoke", "Guest port 60h " + make + "/" + release +
                " requested=" + ms + "ms observed=" + duration + "ms");
            return true;
        });
    }

    private void stress() throws Exception {
        int count = 1;
        int iterations = 0;
        long started = SystemClock.elapsedRealtime();
        while (SystemClock.elapsedRealtime() - started < stressMs) {
            final float[] p = controlPoints();
            down = SystemClock.uptimeMillis();
            touch(MotionEvent.ACTION_DOWN, p[0], p[1]);
            touch(MotionEvent.ACTION_MOVE, p[2], p[3]);
            await("Zátěž: směr", () -> color(.15f) == 0x55ff55);
            // Hold the same joystick pointer across many overlapping actions.
            for (int i = 0; i < 20; i++) {
                touch(MotionEvent.ACTION_POINTER_DOWN | (1 << MotionEvent.ACTION_POINTER_INDEX_SHIFT),
                    p[2], p[3], p[4], p[5]);
                touch(MotionEvent.ACTION_POINTER_DOWN | (2 << MotionEvent.ACTION_POINTER_INDEX_SHIFT),
                    p[2], p[3], p[4], p[5], p[6], p[7]);
                count = (count + 1) & 3;
                final int expected = ALT_COUNTS[count];
                await("Zátěž: Alt a směr současně", () -> color(.85f) == expected && color(.15f) == 0x55ff55);
                await("Zátěž: uvolnění Alt", () -> color(.65f) == 0x5555ff);
                touch(MotionEvent.ACTION_POINTER_UP | (2 << MotionEvent.ACTION_POINTER_INDEX_SHIFT),
                    p[2], p[3], p[4], p[5], p[6], p[7]);
                touch(MotionEvent.ACTION_POINTER_UP | (1 << MotionEvent.ACTION_POINTER_INDEX_SHIFT),
                    p[2], p[3], p[4], p[5]);
                iterations++;
                SystemClock.sleep(650);
            }
            touch(MotionEvent.ACTION_UP, p[2], p[3]);
            await("Zátěž: uvolnění směru", () -> color(.15f) == 0x5555ff);
            exerciseLifecycle(iterations);
            android.util.Log.i("DynaSmoke", "stress actions=" + iterations + " elapsedMs=" +
                (SystemClock.elapsedRealtime() - started) + " " + NativeDos.diagnostics());
        }
        result.putLong("stressElapsedMs", SystemClock.elapsedRealtime() - started);
        result.putInt("stressActionPairs", iterations);
        report("stress");
    }

    private void exerciseLifecycle(int iterations) throws Exception {
        runOnMainSync(activity::onBackPressed);
        runOnMainSync(() -> click(activity.getWindow().getDecorView(), "Pauza"));
        await("Zátěž: emulace čeká v pauze", () -> NativeDos.diagnostics().contains("waiting=1"));
        runOnMainSync(() -> click(activity.getWindow().getDecorView(), "Pokračovat"));
        runOnMainSync(activity::onBackPressed);
        await("Zátěž: návrat z nabídky", () -> onUi(activity::canTouch));
        if (iterations % 100 == 0) {
            runOnMainSync(() -> activity.moveTaskToBack(true));
            await("Zátěž: uspání na pozadí", () -> NativeDos.diagnostics().contains("waiting=1"));
            try (var fd = getUiAutomation().executeShellCommand(
                    "am start -W -n com.martinchyla13.dynablaster/.MainActivity");
                    var output = new android.os.ParcelFileDescriptor.AutoCloseInputStream(fd)) {
                output.readAllBytes();
            }
            await("Zátěž: návrat do aplikace", () -> onUi(activity::canTouch));
            verifyAudioDetach();
        }
    }

    private void verifyAudioDetach() throws Exception {
        NativeDos.suppressAudioOutputForTest(true);
        try {
            await("Odpojení audia", () -> !NativeDos.audioReady());
            SystemClock.sleep(2500);
            float[] p = controlPoints();
            down = SystemClock.uptimeMillis();
            touch(MotionEvent.ACTION_DOWN, p[0], p[1]);
            touch(MotionEvent.ACTION_MOVE, p[2], p[3]);
            await("Pohyb DOS programu bez zvukového výstupu", () -> color(.15f) == 0x55ff55);
            touch(MotionEvent.ACTION_UP, p[2], p[3]);
            await("Uvolnění pohybu bez zvukového výstupu", () -> color(.15f) == 0x5555ff);
        } finally {
            NativeDos.suppressAudioOutputForTest(false);
        }
        await("Obnovení nových PCM vzorků po připojení", NativeDos::audioReady);
    }

    private static void click(View root, String title) {
        require(clickText(root, title), "Chybí tlačítko " + title);
    }

    private static boolean clickText(View view, String title) {
        if (view.getVisibility() != View.VISIBLE) return false;
        if (view instanceof android.widget.Button && title.contentEquals(((TextView) view).getText()))
            return view.performClick();
        if (view instanceof ViewGroup group) {
            for (int i = 0; i < group.getChildCount(); i++)
                if (clickText(group.getChildAt(i), title)) return true;
        }
        return false;
    }

    private int color(float y) {
        generation = NativeDos.frame(generation, dimensions, pixels);
        int width = dimensions[0], height = dimensions[1];
        if (width != 320 || height != 200) return -1;
        return pixels[(int) (height * y) * width + width / 2] & 0xffffff;
    }

    private boolean onUi(BooleanSupplier condition) {
        boolean[] answer = new boolean[1];
        runOnMainSync(() -> answer[0] = condition.getAsBoolean());
        return answer[0];
    }

    private void touch(int action, float... positions) { touch(action, 0, positions); }

    private void touch(int action, int firstId, float... positions) {
        int count = positions.length / 2;
        MotionEvent.PointerProperties[] properties = new MotionEvent.PointerProperties[count];
        MotionEvent.PointerCoords[] coords = new MotionEvent.PointerCoords[count];
        for (int i = 0; i < count; i++) {
            properties[i] = new MotionEvent.PointerProperties();
            properties[i].id = firstId + i;
            properties[i].toolType = MotionEvent.TOOL_TYPE_FINGER;
            coords[i] = new MotionEvent.PointerCoords();
            coords[i].x = positions[i * 2];
            coords[i].y = positions[i * 2 + 1];
            coords[i].pressure = coords[i].size = 1;
        }
        MotionEvent event = MotionEvent.obtain(down, SystemClock.uptimeMillis(), action, count,
            properties, coords, 0, 0, 1, 1, 0, 0, InputDevice.SOURCE_TOUCHSCREEN, 0);
        runOnMainSync(() -> activity.dispatchTouchEvent(event));
        event.recycle();
    }

    private static void await(String title, BooleanSupplier condition) {
        long deadline = SystemClock.uptimeMillis() + 45000;
        while (SystemClock.uptimeMillis() < deadline) {
            if (condition.getAsBoolean()) return;
            SystemClock.sleep(50);
        }
        throw new AssertionError(title);
    }

    private static void require(boolean condition, String message) {
        if (!condition) throw new AssertionError(message);
    }

    private static boolean findText(View view, String text) {
        if (view.getVisibility() != View.VISIBLE) return false;
        if (view instanceof TextView && text.contentEquals(((TextView) view).getText())) return true;
        if (view instanceof ViewGroup group) {
            for (int i = 0; i < group.getChildCount(); i++) if (findText(group.getChildAt(i), text)) return true;
        }
        return false;
    }

    private static GameView findGame(View view) {
        if (view instanceof GameView) return (GameView) view;
        if (view instanceof ViewGroup group) {
            for (int i = 0; i < group.getChildCount(); i++) {
                GameView found = findGame(group.getChildAt(i));
                if (found != null) return found;
            }
        }
        return null;
    }
}
