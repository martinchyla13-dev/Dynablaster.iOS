package com.martinchyla13.dynablaster;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.Intent;
import android.content.SharedPreferences;
import android.graphics.Color;
import android.graphics.Bitmap;
import android.graphics.Insets;
import android.graphics.Typeface;
import android.hardware.input.InputManager;
import android.net.Uri;
import android.os.Bundle;
import android.text.InputFilter;
import android.text.InputType;
import android.view.Gravity;
import android.view.InputDevice;
import android.view.KeyEvent;
import android.view.MotionEvent;
import android.view.View;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.widget.Button;
import android.widget.CheckBox;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.SeekBar;
import android.widget.TextView;
import android.widget.Toast;
import java.io.File;
import java.util.Locale;

public final class MainActivity extends Activity implements InputManager.InputDeviceListener {
    private static final int DIRECTORY = 1, ZIP = 2, DIAGNOSTICS = 3, BOMB_PHOTO = 4;
    private static final String[] DOS_LABELS = {"Levý Alt", "Pravý Alt", "Mezerník", "Enter", "Levý Ctrl"};
    private static final int[] DOS_KEYS = {6, 9, 5, 7, 10};
    private static final String[] PULSE_LABELS = {"100 ms", "200 ms", "500 ms"};
    private static final int[] PULSES = {100, 200, 500};
    private static final int DEFAULT_DETONATE_KEY = 4; // Left Ctrl in DOS_KEYS.
    private static final int DEFAULT_DETONATE_PULSE = 1;
    private SharedPreferences preferences;
    private FrameLayout root, safe;
    private LinearLayout home, toolbar, dosKeyboard;
    private GameView gameView;
    private BombPhoto bombPhotoStore;
    private BombSprites bombSprites;
    private Bitmap bombPhoto;
    private TextView status;
    private Button handle, pause, done;
    private File game;
    private Thread session;
    private static Thread activeWorker;
    private SessionDiagnostics diagnostics;
    private Boolean loggedSuspension;
    private boolean hasFrame, running, paused, foreground, focused, modal, expanded, importing, restart;
    private boolean controllerConnected;
    private String pendingPassword;
    private int touchDirection, controllerDirection, analogDirection, dpadMask, activeDirection;
    private final int[] actionSources = new int[9];

    @Override public void onCreate(Bundle saved) {
        super.onCreate(saved);
        preferences = getSharedPreferences("ovladani", MODE_PRIVATE);
        root = new FrameLayout(this);
        root.setBackgroundColor(Color.BLACK);
        safe = new FrameLayout(this);
        root.addView(safe, fill());
        setContentView(root);
        gameView = new GameView(this, preferences);
        safe.addView(gameView, fill());
        bombPhotoStore = new BombPhoto(this);
        bombSprites = new BombSprites(this);
        bombPhoto = bombPhotoStore.load();
        applyBombPhoto();
        buildHome();
        buildToolbar();
        buildDosKeyboard();
        root.setOnApplyWindowInsetsListener((view, insets) -> {
            Insets protection;
            if (android.os.Build.VERSION.SDK_INT >= 30) {
                protection = insets.getInsets(WindowInsets.Type.displayCutout() | WindowInsets.Type.systemGestures());
            } else {
                Insets gestures = insets.getSystemGestureInsets();
                android.view.DisplayCutout cutout = insets.getDisplayCutout();
                protection = cutout == null ? gestures : Insets.max(gestures, Insets.of(cutout.getSafeInsetLeft(),
                    cutout.getSafeInsetTop(), cutout.getSafeInsetRight(), cutout.getSafeInsetBottom()));
            }
            FrameLayout.LayoutParams safeLayout = fill();
            safeLayout.setMargins(protection.left, protection.top, protection.right, protection.bottom);
            safe.setLayoutParams(safeLayout);
            FrameLayout.LayoutParams handleLayout = new FrameLayout.LayoutParams(dp(58), dp(36),
                Gravity.TOP | Gravity.CENTER_HORIZONTAL);
            handleLayout.topMargin = protection.top;
            handle.setLayoutParams(handleLayout);
            return insets;
        });
        root.requestApplyInsets();
        getSystemService(InputManager.class).registerInputDeviceListener(this, null);
        controllersChanged();
        game = new GameFiles(this).installed();
        showHome();
        if (game != null) startSession();
        else {
            // Only stage the first import. Never replace a previously installed game.
            File dir = getExternalFilesDir(null);
            File archive = dir == null ? null : new File(dir, "game.zip");
            if (archive != null && archive.isFile()) importGame(Uri.fromFile(archive), false);
        }
    }

    private int dp(float n) { return Math.round(n * getResources().getDisplayMetrics().density); }
    private FrameLayout.LayoutParams fill() { return new FrameLayout.LayoutParams(-1, -1); }

    private void immerse() {
        if (!root.isAttachedToWindow()) return;
        if (android.os.Build.VERSION.SDK_INT >= 30) {
            getWindow().setDecorFitsSystemWindows(false);
            WindowInsetsController controller = getWindow().getInsetsController();
            if (controller != null) {
                controller.setSystemBarsBehavior(WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
                controller.hide(WindowInsets.Type.systemBars());
            }
        } else {
            getWindow().getDecorView().setSystemUiVisibility(View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY |
                View.SYSTEM_UI_FLAG_FULLSCREEN | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION |
                View.SYSTEM_UI_FLAG_LAYOUT_STABLE | View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN |
                View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION);
        }
    }

    @Override public void onWindowFocusChanged(boolean value) {
        super.onWindowFocusChanged(value);
        focused = value;
        if (value) immerse();
        updateSuspended();
    }

    @Override protected void onResume() {
        super.onResume();
        foreground = true;
        root.post(this::immerse);
        updateSuspended();
    }

    @Override protected void onPause() {
        foreground = false;
        updateSuspended();
        super.onPause();
    }

    @Override protected void onDestroy() {
        getSystemService(InputManager.class).unregisterInputDeviceListener(this);
        if (session != null) NativeDos.stop();
        super.onDestroy();
    }

    private Button button(String title, Runnable action) {
        Button button = new Button(this);
        button.setText(title);
        button.setAllCaps(false);
        button.setOnClickListener(view -> action.run());
        return button;
    }

    private void buildHome() {
        home = new LinearLayout(this);
        home.setOrientation(LinearLayout.VERTICAL);
        home.setGravity(Gravity.CENTER);
        safe.addView(home, fill());
        TextView title = new TextView(this);
        title.setText("Dyna Blaster");
        title.setTextSize(32);
        title.setTypeface(Typeface.DEFAULT, Typeface.BOLD);
        title.setGravity(Gravity.CENTER);
        home.addView(title);
        status = new TextView(this);
        status.setGravity(Gravity.CENTER);
        status.setPadding(dp(15), dp(10), dp(15), dp(10));
        home.addView(status);
        LinearLayout actions = new LinearLayout(this);
        actions.setGravity(Gravity.CENTER);
        actions.addView(button("Importovat složku", () -> choose(DIRECTORY)));
        actions.addView(button("Importovat ZIP", () -> choose(ZIP)));
        actions.addView(button("Hrát", () -> { if (game != null) startSession(); }));
        home.addView(actions);
        home.addView(button("Nastavení", this::settings));
    }

    private void buildToolbar() {
        toolbar = new LinearLayout(this);
        toolbar.setGravity(Gravity.CENTER);
        FrameLayout.LayoutParams bar = new FrameLayout.LayoutParams(-2, -2,
            Gravity.TOP | Gravity.CENTER_HORIZONTAL);
        bar.topMargin = dp(34);
        safe.addView(toolbar, bar);
        pause = button("Pauza", () -> { togglePause(); if (!paused) setExpanded(false); });
        toolbar.addView(pause);
        toolbar.addView(button("Heslo", this::password));
        toolbar.addView(button("Enter", () -> { setExpanded(false); toolbarKey(7); }));
        toolbar.addView(button("Esc", () -> { setExpanded(false); toolbarKey(8); }));
        toolbar.addView(button("Nastavení", this::settings));
        toolbar.addView(button("Zavřít lištu", () -> setExpanded(false)));
        handle = button("⌄", () -> setExpanded(!expanded));
        handle.setContentDescription("Herní nabídka");
        handle.setTextSize(24);
        handle.setPadding(0, 0, 0, 0);
        handle.setMinHeight(0);
        handle.setMinimumHeight(0);
        handle.setBackgroundColor(Color.TRANSPARENT);
        root.addView(handle, new FrameLayout.LayoutParams(dp(58), dp(36),
            Gravity.TOP | Gravity.CENTER_HORIZONTAL));
        done = button("Hotovo", () -> editLayout(false));
        safe.addView(done, new FrameLayout.LayoutParams(-2, -2, Gravity.TOP | Gravity.CENTER_HORIZONTAL));
        done.setVisibility(View.GONE);
    }

    private void buildDosKeyboard() {
        dosKeyboard = new LinearLayout(this);
        dosKeyboard.setGravity(Gravity.CENTER);
        dosKeyboard.setBackgroundColor(0xe0202020);
        FrameLayout.LayoutParams layout = new FrameLayout.LayoutParams(
            -1, -2, Gravity.BOTTOM | Gravity.CENTER_HORIZONTAL);
        layout.leftMargin = dp(64);
        layout.rightMargin = dp(88);
        safe.addView(dosKeyboard, layout);
        String[] labels = {"L Alt", "P Alt", "Mezera", "Enter", "Ctrl"};
        for (int i = 0; i < DOS_KEYS.length; i++) {
            final int key = DOS_KEYS[i];
            Button button = button(labels[i], () -> {
                if (running && !isSuspended()) NativeDos.actionPulse(key, detonateMs(), 3, true);
            });
            button.setContentDescription("DOS " + DOS_LABELS[i]);
            button.setMinWidth(0);
            button.setMinimumWidth(0);
            button.setPadding(0, 0, 0, 0);
            dosKeyboard.addView(button, new LinearLayout.LayoutParams(0, -2, 1));
        }
        Button close = button("×", () -> dosKeyboard.setVisibility(View.GONE));
        close.setContentDescription("Skrýt DOS klávesnici");
        close.setMinWidth(0);
        close.setMinimumWidth(0);
        dosKeyboard.addView(close, new LinearLayout.LayoutParams(dp(34), -2));
        dosKeyboard.setVisibility(View.GONE);
    }

    private void showHome() {
        dosKeyboard.setVisibility(View.GONE);
        home.setVisibility(View.VISIBLE);
        status.setText(game == null ? "Vyberte původní DOS soubory hry se souborem DYNA.EXE."
                : "Hra je připravena ke spuštění.");
        handle.setVisibility(View.GONE);
        toolbar.setVisibility(View.GONE);
    }

    private void choose(int request) {
        if (importing || running) return;
        Intent intent = new Intent(request == DIRECTORY ? Intent.ACTION_OPEN_DOCUMENT_TREE : Intent.ACTION_OPEN_DOCUMENT);
        if (request == ZIP) {
            intent.addCategory(Intent.CATEGORY_OPENABLE);
            intent.setType("*/*");
        }
        intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
        try {
            startActivityForResult(intent, request);
        } catch (android.content.ActivityNotFoundException exception) {
            message("V zařízení chybí výběr souborů.");
        }
    }

    @Override protected void onActivityResult(int request, int result, Intent data) {
        super.onActivityResult(request, result, data);
        if (result != RESULT_OK || data == null || data.getData() == null) return;
        if (request == DIRECTORY || request == ZIP) importGame(data.getData(), request == DIRECTORY);
        if (request == DIAGNOSTICS) writeDiagnostics(data.getData());
        if (request == BOMB_PHOTO) importBombPhoto(data.getData());
    }

    private void applyBombPhoto() {
        gameView.setBombPhoto(preferences.getBoolean("useBombPhoto", false) ? bombPhoto : null);
        gameView.setFieldBombPhoto(preferences.getBoolean("useBombInGame", false)
            && bombSprites.count() > 0 ? bombPhoto : null, bombSprites);
    }

    private void bombPhotoSettings() {
        LinearLayout panel = new LinearLayout(this);
        panel.setOrientation(LinearLayout.VERTICAL);
        panel.setPadding(dp(16), dp(4), dp(16), dp(8));
        panel.setGravity(Gravity.CENTER_HORIZONTAL);
        if (bombPhoto != null) {
            android.widget.ImageView preview = new android.widget.ImageView(this);
            preview.setContentDescription("Náhled vzhledu bomby");
            preview.setImageBitmap(bombPhoto);
            panel.addView(preview, new LinearLayout.LayoutParams(dp(64), dp(64)));
        }
        CheckBox inGame = new CheckBox(this);
        inGame.setText("Použít ve hře");
        inGame.setEnabled(bombPhoto != null && bombSprites.count() > 0);
        inGame.setChecked(inGame.isEnabled() && preferences.getBoolean("useBombInGame", false));
        inGame.setOnCheckedChangeListener((view, enabled) -> {
            preferences.edit().putBoolean("useBombInGame", enabled).apply();
            applyBombPhoto();
        });
        panel.addView(inGame);
        TextView reason = new TextView(this);
        reason.setText("Uložené stavy bomby: " + bombSprites.count() +
            ". Pro novou fázi blikání nebo jiný podklad přidej vzorek přímo z rozehrané hry.");
        panel.addView(reason);
        CheckBox buttonPhoto = new CheckBox(this);
        buttonPhoto.setText("Použít jako tlačítko");
        buttonPhoto.setEnabled(bombPhoto != null);
        buttonPhoto.setChecked(bombPhoto != null && preferences.getBoolean("useBombPhoto", false));
        buttonPhoto.setOnCheckedChangeListener((view, enabled) -> {
            preferences.edit().putBoolean("useBombPhoto", enabled).apply();
            applyBombPhoto();
        });
        panel.addView(buttonPhoto);
        ScrollView scroll = new ScrollView(this);
        scroll.addView(panel);
        AlertDialog dialog = new AlertDialog.Builder(this).setTitle("Vlastní vzhled bomby")
            .setView(scroll).setPositiveButton("Hotovo", null).create();
        panel.addView(button("Vybrat fotografii", () -> {
            dialog.dismiss();
            Intent picker = new Intent(Intent.ACTION_OPEN_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE).setType("image/*");
            try {
                startActivityForResult(picker, BOMB_PHOTO);
            } catch (android.content.ActivityNotFoundException error) {
                message("V zařízení chybí výběr fotografií.");
            }
        }));
        if (running && hasFrame && bombPhoto != null && bombSprites.canAdd()) {
            panel.addView(button("Naučit stav bomby", () -> {
                Bitmap frame = gameView.captureRawFrame();
                if (frame == null) {
                    message("Herní snímek není právě k dispozici.");
                    return;
                }
                dialog.dismiss();
                root.post(() -> teachBombTile(frame));
            }));
        }
        if (bombSprites.count() > 0) panel.addView(button("Resetovat kalibraci", () -> {
            new AlertDialog.Builder(this).setTitle("Resetovat kalibraci?")
                .setMessage("Uložené vzorky políček se smažou. Fotografie zůstane uložená.")
                .setNegativeButton("Zrušit", null)
                .setPositiveButton("Resetovat", (confirm, which) -> {
                    bombSprites.clear();
                    preferences.edit().remove("useBombInGame").apply();
                    applyBombPhoto();
                    dialog.dismiss();
                }).show();
        }));
        if (bombPhoto != null) panel.addView(button("Obnovit původní vzhled", () -> {
            bombPhotoStore.remove();
            bombPhoto = null;
            bombSprites.clear();
            preferences.edit().remove("useBombPhoto").remove("useBombInGame").apply();
            applyBombPhoto();
            dialog.dismiss();
        }));
        showDialog(dialog);
    }

    private void teachBombTile(Bitmap frame) {
        LinearLayout panel = new LinearLayout(this);
        panel.setOrientation(LinearLayout.VERTICAL);
        panel.setPadding(dp(6), dp(2), dp(6), dp(2));
        TextView tip = new TextView(this);
        tip.setText("Klepni na bombu. Tažením posuneš mapu.");
        panel.addView(tip);
        LinearLayout body = new LinearLayout(this);
        panel.addView(body, new LinearLayout.LayoutParams(-1, 0, 1));

        LinearLayout previews = new LinearLayout(this);
        previews.setPadding(dp(4), 0, 0, 0);
        previews.setOrientation(LinearLayout.VERTICAL);
        android.widget.ImageView bombPreview = tilePreview(previews, "Bomba");
        android.widget.ImageView emptyPreview = tilePreview(previews, "Prázdné");
        android.widget.ImageView resultPreview = tilePreview(previews, "Výsledek");
        ScrollView previewScroll = new ScrollView(this);
        previewScroll.addView(previews);

        AlertDialog dialog = new AlertDialog.Builder(this).setView(panel)
            .setNegativeButton("Zrušit", null).setPositiveButton("Potvrdit", null).create();
        BombTileSelection[] holder = new BombTileSelection[1];
        TextView dimensions = new TextView(this);
        BombTileSelection selection = new BombTileSelection(this, frame, bombSprites.gridFor(frame), () -> {
            BombTileSelection current = holder[0];
            boolean selected = !current.bomb.isEmpty() && !current.empty.isEmpty()
                && !current.bomb.equals(current.empty);
            dialog.getButton(AlertDialog.BUTTON_POSITIVE).setEnabled(selected);
            tip.setText(current.bomb.isEmpty() ? "Klepni na bombu. Tažením posuneš mapu."
                : !selected ? "Klepni na prázdné políčko se stejným podkladem."
                : "Porovnej náhledy. Dalším klepnutím můžeš začít znovu.");
            dimensions.setText(current.gridLabel());
            bombPreview.setImageBitmap(tileBitmap(frame, current.bomb));
            emptyPreview.setImageBitmap(tileBitmap(frame, current.empty));
            resultPreview.setImageBitmap(selected ? tileResult(frame, current.bomb, current.empty) : null);
        });
        holder[0] = selection;
        dimensions.setText(selection.gridLabel());
        body.addView(selection, new LinearLayout.LayoutParams(0, -1, 1));
        body.addView(previewScroll, new LinearLayout.LayoutParams(dp(78), -1));

        LinearLayout actions = new LinearLayout(this);
        actions.addView(button("−", () -> selection.zoomBy(1 / 1.5f)));
        actions.addView(button("+", () -> selection.zoomBy(1.5f)));
        actions.addView(button("Znovu vybrat", selection::clearSelection));
        panel.addView(actions);
        if (selection.canAdjustGrid()) {
            LinearLayout tuning = new LinearLayout(this);
            tuning.setGravity(Gravity.CENTER_VERTICAL);
            tuning.addView(dimensions);
            for (int[] delta : new int[][] {{-1,0,0,0}, {1,0,0,0}, {0,-1,0,0}, {0,1,0,0},
                    {0,0,-1,0}, {0,0,1,0}, {0,0,0,-1}, {0,0,0,1}}) {
                String label = delta[0] != 0 ? (delta[0] > 0 ? "Š+" : "Š−")
                    : delta[1] != 0 ? (delta[1] > 0 ? "V+" : "V−")
                    : delta[2] != 0 ? (delta[2] > 0 ? "→" : "←") : (delta[3] > 0 ? "↓" : "↑");
                Button adjust = button(label, () -> selection.adjustGrid(delta[0], delta[1], delta[2], delta[3]));
                adjust.setMinWidth(dp(40));
                adjust.setMinimumWidth(dp(40));
                adjust.setPadding(dp(4), 0, dp(4), 0);
                tuning.addView(adjust);
            }
            android.widget.HorizontalScrollView strip = new android.widget.HorizontalScrollView(this);
            strip.addView(tuning);
            strip.setVisibility(View.GONE);
            panel.addView(strip);
            actions.addView(button("Doladit", () ->
                strip.setVisibility(strip.getVisibility() == View.VISIBLE ? View.GONE : View.VISIBLE)));
        }
        showDialog(dialog);
        if (dialog.getWindow() != null) {
            dialog.getWindow().setLayout(Math.max(dp(320), safe.getWidth()), Math.max(dp(220), safe.getHeight()));
            dialog.getWindow().setBackgroundDrawable(new android.graphics.drawable.ColorDrawable(0xff202124));
        }
        Button save = dialog.getButton(AlertDialog.BUTTON_POSITIVE);
        save.setEnabled(false);
        save.setOnClickListener(view -> {
            try {
                bombSprites.add(frame, selection.bomb, selection.empty);
                preferences.edit().putBoolean("useBombInGame", true).apply();
                applyBombPhoto();
                dialog.dismiss();
                setExpanded(false);
            } catch (IllegalArgumentException error) {
                message(error.getMessage() + " Zkus jiný podklad nebo dolaď mřížku.");
            } catch (java.io.IOException error) {
                message("Vzorek se nepodařilo uložit.");
            }
        });
    }

    private android.widget.ImageView tilePreview(LinearLayout parent, String title) {
        TextView label = new TextView(this);
        label.setText(title);
        parent.addView(label);
        android.widget.ImageView image = new android.widget.ImageView(this);
        image.setContentDescription("Náhled: " + title);
        parent.addView(image, new LinearLayout.LayoutParams(dp(56), dp(48)));
        return image;
    }

    private Bitmap tileBitmap(Bitmap frame, android.graphics.Rect area) {
        return area.isEmpty() ? null :
            Bitmap.createBitmap(frame, area.left, area.top, area.width(), area.height());
    }

    private Bitmap tileResult(Bitmap frame, android.graphics.Rect bomb, android.graphics.Rect empty) {
        int w = bomb.width(), h = bomb.height();
        int[] foreground = new int[w * h], background = new int[w * h];
        frame.getPixels(foreground, 0, w, bomb.left, bomb.top, w, h);
        frame.getPixels(background, 0, w, empty.left, empty.top, w, h);
        try {
            BombSprites.Sample sample = new BombSprites.Sample(w, h, frame.getWidth(),
                frame.getHeight(), 0, 0, foreground, background);
            Bitmap result = tileBitmap(frame, empty).copy(Bitmap.Config.ARGB_8888, true);
            float r = .46f * Math.min(sample.sprite.width(), sample.sprite.height());
            float x = sample.sprite.exactCenterX(), y = sample.sprite.exactCenterY();
            new android.graphics.Canvas(result).drawBitmap(bombPhoto, null,
                new android.graphics.RectF(x - r, y - r, x + r, y + r),
                new android.graphics.Paint(android.graphics.Paint.FILTER_BITMAP_FLAG));
            return result;
        } catch (IllegalArgumentException error) {
            return null;
        }
    }

    private void importBombPhoto(Uri uri) {
        new Thread(() -> {
            try {
                Bitmap source = BombPhoto.decode(this, uri);
                runOnUiThread(() -> { if (!isDestroyed()) showBombCrop(source); });
            } catch (java.io.IOException | RuntimeException error) {
                runOnUiThread(() -> message("Fotografii se nepodařilo otevřít."));
            }
        }, "Načtení fotografie bomby").start();
    }

    private void showBombCrop(Bitmap source) {
        LinearLayout panel = new LinearLayout(this);
        panel.setOrientation(LinearLayout.VERTICAL);
        TextView tip = new TextView(this);
        tip.setGravity(Gravity.CENTER);
        tip.setText("Posuň fotografii prstem. Přibliž ji dvěma prsty.");
        panel.addView(tip);
        BombPhotoCrop crop = new BombPhotoCrop(this, source);
        int height = Math.max(dp(72), Math.min(dp(210), safe.getHeight() - dp(185)));
        panel.addView(crop, new LinearLayout.LayoutParams(-1, height));
        ScrollView scroll = new ScrollView(this);
        scroll.addView(panel);
        AlertDialog dialog = new AlertDialog.Builder(this).setTitle("Kruhový ořez")
            .setView(scroll).setNegativeButton("Zrušit", null)
            .setPositiveButton("Uložit", null).create();
        showDialog(dialog);
        dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener(view -> {
            Bitmap result = crop.render();
            dialog.dismiss();
            root.post(() -> saveBombPhoto(result));
        });
    }

    private void saveBombPhoto(Bitmap result) {
        // Encoding a fixed 256px image is a one-off operation; the game draws only the cached bitmap.
        try {
            bombPhotoStore.save(result);
            if (bombPhoto == null) preferences.edit().putBoolean("useBombPhoto", true).apply();
            bombPhoto = result;
            applyBombPhoto();
            bombPhotoSettings();
        } catch (java.io.IOException | RuntimeException error) {
            message("Vzhled bomby se nepodařilo uložit.");
        }
    }

    private void chooseDiagnosticsFile() {
        Intent intent = new Intent(Intent.ACTION_CREATE_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE).setType("text/plain")
            .putExtra(Intent.EXTRA_TITLE, "dyna-blaster-diagnostika.txt");
        try {
            startActivityForResult(intent, DIAGNOSTICS);
        } catch (android.content.ActivityNotFoundException exception) {
            message("V zařízení chybí výběr souborů.");
        }
    }

    private void writeDiagnostics(Uri destination) {
        String header = "Dyna Blaster / sestavení 7\n" +
            android.os.Build.MANUFACTURER + " " + android.os.Build.MODEL +
            " / Android " + android.os.Build.VERSION.RELEASE + "\n" +
            "Odpálit: " + DOS_LABELS[preferences.getInt("detonateKey", DEFAULT_DETONATE_KEY)] +
            " / " + detonateMs() + " ms\n";
        new Thread(() -> {
            try (var output = getContentResolver().openOutputStream(destination, "wt")) {
                if (output == null) throw new java.io.IOException("Výstup nelze otevřít");
                String report = header + NativeDos.diagnostics() + "\n\n" + NativeDos.inputTrace();
                output.write(report.getBytes(java.nio.charset.StandardCharsets.UTF_8));
                runOnUiThread(() -> message("Diagnostický protokol uložen."));
            } catch (java.io.IOException | SecurityException error) {
                runOnUiThread(() -> message("Diagnostiku se nepodařilo uložit."));
            }
        }, "Export diagnostiky").start();
    }

    void importGame(Uri uri, boolean tree) {
        if (uri == null || running || importing) return;
        importing = true;
        status.setText("Importuji soubory hry…");
        new Thread(() -> {
            try {
                File imported = new GameFiles(this).install(uri, tree);
                runOnUiThread(() -> {
                    importing = false;
                    if (isDestroyed()) return;
                    game = imported;
                    android.util.Log.i("TVImport", "Dyna: imported");
                    bombSprites.clear();
                    preferences.edit().remove("useBombInGame").apply();
                    applyBombPhoto();
                    startSession();
                });
            } catch (Exception exception) {
                runOnUiThread(() -> {
                    importing = false;
                    if (isDestroyed()) return;
                    showHome();
                    android.util.Log.w("TVImport", "Dyna: failed");
                    message("Import se nezdařil. " + exception.getLocalizedMessage());
                });
            }
        }, "Import hry").start();
    }

    private void startSession() {
        if (session != null || game == null || importing || isDestroyed()) return;
        if (activeWorker != null) {
            // A previous Activity may still be cleaning up its DOS session.
            root.postDelayed(this::startSession, 100);
            return;
        }
        running = true;
        getWindow().addFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        hasFrame = false;
        paused = false;
        loggedSuspension = null;
        NativeDos.prepare();
        NativeDos.volume(preferences.getFloat("volume", 1));
        clearInput();
        gameView.clearFrame();
        home.setVisibility(View.GONE);
        setExpanded(false);
        updateSuspended();
        String path = game.getAbsolutePath();
        session = new Thread(() -> {
            String error = NativeDos.run(path);
            runOnUiThread(() -> {
                activeWorker = null;
                sessionEnded(error);
            });
        }, "DOSBox");
        activeWorker = session;
        diagnostics = new SessionDiagnostics();
        diagnostics.start();
        session.start();
    }

    private void sessionEnded(String error) {
        diagnostics.stop();
        diagnostics = null;
        session = null;
        running = false;
        getWindow().clearFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        hasFrame = false;
        if (isDestroyed()) return;
        if (restart) {
            restart = false;
            startSession();
            return;
        }
        gameView.clearFrame();
        showHome();
        if (error != null) message("Emulace se ukončila. Podrobnosti jsou v Logcatu.");
    }

    private void stopSession(boolean restartGame) {
        if (!running) return;
        restart = restartGame;
        pendingPassword = null;
        clearInput();
        NativeDos.stop();
    }

    void frameAvailable() {
        if (diagnostics != null) diagnostics.framePresented();
        if (!hasFrame) {
            hasFrame = true;
            android.util.Log.i("TVImport", "Dyna: first frame");
            updateToolbar();
        }
    }

    boolean sessionActive() { return running; }
    boolean isSuspended() { return paused || modal || !foreground || !focused || gameView.editing; }
    boolean canTouch() { return running && hasFrame && !isSuspended() && !expanded; }

    private void updateSuspended() {
        if (!running) return;
        boolean suspended = isSuspended();
        if (suspended) clearInput();
        NativeDos.pause(suspended);
        if (loggedSuspension == null || loggedSuspension != suspended) {
            loggedSuspension = suspended;
            android.util.Log.i("DynaHealth", "suspended=" + suspended + " foreground=" + foreground +
                " focus=" + focused + " userPause=" + paused + " dialog=" + modal +
                " editor=" + gameView.editing);
        }
        if (!suspended && pendingPassword != null) {
            for (char value : pendingPassword.toCharArray()) NativeDos.character(value);
            pendingPassword = null;
        }
        gameView.invalidate();
    }

    private void togglePause() {
        if (!running) return;
        paused = !paused;
        updateSuspended();
        updateToolbar();
    }

    private void toolbarKey(int key) {
        if (running && !isSuspended()) {
            NativeDos.key(key, true);
            root.postDelayed(() -> { if (running) NativeDos.key(key, false); }, 100);
        }
    }

    private void setExpanded(boolean value) {
        expanded = value;
        clearInput();
        toolbar.animate().cancel();
        updateToolbar();
        if (value && toolbar.getVisibility() == View.VISIBLE) {
            pause.requestFocus();
            toolbar.setTranslationY(-dp(18));
            toolbar.animate().translationY(0).setDuration(140).start();
        } else {
            toolbar.setTranslationY(0);
        }
    }

    private void updateToolbar() {
        boolean show = running && !gameView.editing;
        handle.setVisibility(View.GONE);
        handle.setText(expanded ? "⌃" : "⌄");
        toolbar.setBackgroundColor(0xe01b2334);
        handle.setTextColor(0x59ffffff);
        toolbar.setVisibility(show && expanded ? View.VISIBLE : View.GONE);
        toolbar.setAlpha(1f);
        pause.setText(paused ? "Pokračovat" : "Pauza");
    }

    void clearInput() {
        if (gameView == null) return;
        gameView.clearTouch();
        touchDirection = controllerDirection = analogDirection = dpadMask = activeDirection = 0;
        java.util.Arrays.fill(actionSources, 0);
        if (running) NativeDos.release();
    }

    void touchDirection(int direction) {
        touchDirection = direction;
        updateDirection();
    }

    void touchAction(int key, boolean down) { action(key, 1, down); }

    private void action(int key, int source, boolean down) {
        int before = actionSources[key];
        int after = down ? before | source : before & ~source;
        actionSources[key] = after;
        if ((before == 0) == (after == 0)) return;
        if (key == 6) {
            NativeDos.actionPulse(DOS_KEYS[preferences.getInt("detonateKey", DEFAULT_DETONATE_KEY)],
                detonateMs(), source, after != 0);
        } else {
            NativeDos.key(key, after != 0);
        }
    }

    private void updateDirection() {
        int next = touchDirection != 0 ? touchDirection : controllerDirection;
        if (next == activeDirection) return;
        if (activeDirection != 0) NativeDos.key(activeDirection, false);
        if (next != 0) NativeDos.key(next, true);
        activeDirection = next;
    }

    private int detonateMs() { return PULSES[preferences.getInt("detonatePulse", DEFAULT_DETONATE_PULSE)]; }

    private Button diagnosticChoice(String title, String preference, String[] labels, int fallback) {
        Button choice = button(title + ": " + labels[preferences.getInt(preference, fallback)], () -> {});
        choice.setOnClickListener(view -> new AlertDialog.Builder(this).setTitle(title)
            .setSingleChoiceItems(labels, preferences.getInt(preference, fallback), (list, position) -> {
                preferences.edit().putInt(preference, position).apply();
                choice.setText(title + ": " + labels[position]);
                list.dismiss();
            }).setNegativeButton("Zavřít", null).show());
        return choice;
    }

    private void password() {
        EditText field = new EditText(this);
        field.setSingleLine();
        field.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_CAP_CHARACTERS);
        field.setFilters(new InputFilter[] { new InputFilter.AllCaps(), new InputFilter.LengthFilter(32) });
        field.setText(preferences.getString("password", ""));
        AlertDialog dialog = new AlertDialog.Builder(this).setTitle("Herní heslo")
            .setMessage("Ve hře otevřete položku PASSWORD a poté zadejte uložené heslo.")
            .setView(field).setNegativeButton("Zavřít", null).setNeutralButton("Uložit", (d, which) ->
                preferences.edit().putString("password", validPassword(field)).apply())
            .setPositiveButton("Zadat do hry", null).create();
        showDialog(dialog);
        dialog.getButton(AlertDialog.BUTTON_POSITIVE).setEnabled(!paused);
        dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener(view -> {
            pendingPassword = validPassword(field);
            dialog.dismiss();
        });
    }

    private String validPassword(EditText field) {
        return field.getText().toString().toUpperCase(Locale.ROOT).replaceAll("[^A-Z0-9]", "");
    }

    private void showDialog(AlertDialog dialog) {
        modal = true;
        updateSuspended();
        dialog.setOnDismissListener(d -> {
            modal = false;
            updateSuspended();
        });
        dialog.show();
    }

    private void settings() {
        ScrollView scroll = new ScrollView(this);
        LinearLayout choices = new LinearLayout(this);
        choices.setOrientation(LinearLayout.VERTICAL);
        choices.setPadding(dp(14), dp(4), dp(14), dp(8));
        scroll.addView(choices);
        AlertDialog dialog = new AlertDialog.Builder(this).setTitle("Nastavení")
            .setView(scroll).setPositiveButton("Hotovo", null).create();
        String[] modes = {"Plovoucí joystick", "Pevný joystick", "Klasické šipky"};
        Button mode = new Button(this);
        mode.setAllCaps(false);
        mode.setText(modes[preferences.getInt("mode", 0)]);
        mode.setOnClickListener(v -> new AlertDialog.Builder(this).setTitle("Ovládání pohybu")
            .setSingleChoiceItems(modes, preferences.getInt("mode", 0), (list, which) -> {
                preferences.edit().putInt("mode", which).apply();
                mode.setText(modes[which]);
                list.dismiss();
                gameView.invalidate();
            }).setNegativeButton("Zavřít", null).show());
        choices.addView(mode);
        choices.addView(diagnosticChoice("Klávesa tlačítka Odpálit", "detonateKey", DOS_LABELS, DEFAULT_DETONATE_KEY));
        choices.addView(diagnosticChoice("Délka stisku Odpálit", "detonatePulse", PULSE_LABELS, DEFAULT_DETONATE_PULSE));
        if (running) {
            choices.addView(button("Zobrazit DOS klávesnici", () -> {
                dialog.dismiss();
                setExpanded(false);
                dosKeyboard.setVisibility(View.VISIBLE);
            }));
        }
        choices.addView(button("Exportovat diagnostiku", () -> {
            dialog.dismiss();
            chooseDiagnosticsFile();
        }));
        choices.addView(button("Vlastní vzhled bomby", () -> {
            dialog.dismiss();
            root.post(this::bombPhotoSettings);
        }));
        choices.addView(button("Výchozí rozložení", () -> {
            SharedPreferences.Editor edit = preferences.edit();
            for (int i = 0; i < 7; i++) edit.remove("x" + i).remove("y" + i);
            for (String key : new String[] {"stickSize", "bombSize", "altSize", "arrowSize"}) edit.remove(key);
            edit.apply();
            dialog.dismiss();
            gameView.invalidate();
        }));
        check(choices, "Roztáhnout obraz na celou plochu", "stretch", true);
        slider(choices, "Hlasitost", "volume", 0, 1, 1);
        slider(choices, "Velikost joysticku", "stickSize", 64, 150, 112);
        slider(choices, "Citlivost joysticku", "gain", .5f, 2, 1);
        slider(choices, "Mrtvá zóna joysticku", "dead", 3, 30, 12);
        slider(choices, "Výchylka páčky", "travel", .5f, 1.5f, .9f);
        slider(choices, "Šířka aktivní oblasti joysticku", "zone", .25f, .5f, .48f);
        slider(choices, "Neprůhlednost joysticku", "stickAlpha", 0, 1, .35f);
        slider(choices, "Velikost šipek", "arrowSize", 34, 75, 44);
        slider(choices, "Neprůhlednost šipek", "arrowAlpha", 0, 1, .35f);
        slider(choices, "Velikost tlačítka Bomba", "bombSize", 44, 110, 68);
        slider(choices, "Neprůhlednost tlačítka Bomba", "bombAlpha", 0, 1, .35f);
        slider(choices, "Velikost tlačítka Odpálit", "altSize", 44, 110, 60);
        slider(choices, "Neprůhlednost tlačítka Odpálit", "altAlpha", 0, 1, .35f);
        slider(choices, "Neprůhlednost nabídky", "toolbarAlpha", .12f, 1, .35f);
        slider(choices, "Haptická odezva bomby", "haptics", 0, 1, .35f);
        if (running) {
            choices.addView(button("Restartovat hru", () -> { dialog.dismiss(); stopSession(true); }));
            choices.addView(button("Ukončit hru", () -> { dialog.dismiss(); stopSession(false); }));
        }
        showDialog(dialog);
    }

    private void check(LinearLayout choices, String label, String key, boolean initial) {
        CheckBox check = new CheckBox(this);
        check.setText(label);
        check.setChecked(preferences.getBoolean(key, initial));
        check.setOnCheckedChangeListener((view, value) -> {
            preferences.edit().putBoolean(key, value).apply();
            controllersChanged();
            gameView.invalidate();
        });
        choices.addView(check);
    }

    private void slider(LinearLayout choices, String label, String key, float min, float max, float initial) {
        TextView title = new TextView(this);
        title.setText(label);
        choices.addView(title);
        SeekBar bar = new SeekBar(this);
        bar.setContentDescription(label);
        bar.setMax(100);
        bar.setProgress(Math.round(100 * (preferences.getFloat(key, initial) - min) / (max - min)));
        bar.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
            @Override public void onProgressChanged(SeekBar view, int progress, boolean user) {
                float value = min + (max - min) * progress / 100;
                preferences.edit().putFloat(key, value).apply();
                if ("volume".equals(key)) NativeDos.volume(value);
                gameView.invalidate();
                updateToolbar();
            }
            @Override public void onStartTrackingTouch(SeekBar view) {}
            @Override public void onStopTrackingTouch(SeekBar view) {}
        });
        choices.addView(bar);
    }

    private void editLayout(boolean editing) {
        clearInput();
        gameView.editing = editing;
        done.setVisibility(editing ? View.VISIBLE : View.GONE);
        home.setVisibility(!running && !editing ? View.VISIBLE : View.GONE);
        updateToolbar();
        updateSuspended();
        gameView.invalidate();
    }

    @Override public void onBackPressed() {
        if (dosKeyboard.getVisibility() == View.VISIBLE) dosKeyboard.setVisibility(View.GONE);
        else if (gameView.editing) editLayout(false);
        else if (running && expanded) setExpanded(false);
        else if (running) setExpanded(true);
        else super.onBackPressed();
    }

    private void controllersChanged() {
        boolean connected = false;
        for (int id : InputDevice.getDeviceIds()) {
            InputDevice device = InputDevice.getDevice(id);
            if (device != null && !device.isVirtual() && (device.supportsSource(InputDevice.SOURCE_GAMEPAD)
                || device.supportsSource(InputDevice.SOURCE_JOYSTICK))) connected = true;
        }
        if (controllerConnected != connected) clearInput();
        controllerConnected = connected;
        gameView.controlsVisible = false;
        gameView.invalidate();
    }

    @Override public void onInputDeviceAdded(int id) { controllersChanged(); }
    @Override public void onInputDeviceChanged(int id) { clearInput(); controllersChanged(); }
    @Override public void onInputDeviceRemoved(int id) { clearInput(); controllersChanged(); }

    @Override public boolean dispatchKeyEvent(KeyEvent event) {
        int tvKey = event.getKeyCode();
        if (running && !modal && !gameView.editing && dosKeyboard.getVisibility() != View.VISIBLE
                && (tvKey == KeyEvent.KEYCODE_BUTTON_R1 || tvKey == KeyEvent.KEYCODE_MENU)) {
            if (event.getAction() == KeyEvent.ACTION_DOWN && event.getRepeatCount() == 0)
                setExpanded(!expanded);
            return true;
        }
        // Keep D-pad and confirm keys available to Android focus navigation.
        if (expanded || dosKeyboard.getVisibility() == View.VISIBLE)
            return super.dispatchKeyEvent(event);
        if (!running || !hasFrame || !foreground || !focused || modal || gameView.editing
                || (!event.isFromSource(InputDevice.SOURCE_GAMEPAD)
                    && !event.isFromSource(InputDevice.SOURCE_DPAD)
                    && !event.isFromSource(InputDevice.SOURCE_JOYSTICK)))
            return super.dispatchKeyEvent(event);
        boolean down = event.getAction() == KeyEvent.ACTION_DOWN;
        int code = event.getKeyCode();
        if (code == KeyEvent.KEYCODE_BUTTON_START || code == KeyEvent.KEYCODE_BUTTON_MODE) {
            if (down && event.getRepeatCount() == 0) togglePause();
            return true;
        }
        int direction = switch (code) {
            case KeyEvent.KEYCODE_DPAD_LEFT -> 1;
            case KeyEvent.KEYCODE_DPAD_RIGHT -> 2;
            case KeyEvent.KEYCODE_DPAD_UP -> 3;
            case KeyEvent.KEYCODE_DPAD_DOWN -> 4;
            default -> 0;
        };
        if (direction > 0) {
            int mask = 1 << direction;
            if (!paused && !expanded) {
                dpadMask = down ? dpadMask | mask : dpadMask & ~mask;
                updateControllerDirection();
            }
            return true;
        }
        int key = switch (code) {
            case KeyEvent.KEYCODE_BUTTON_A, KeyEvent.KEYCODE_DPAD_CENTER -> 5;
            case KeyEvent.KEYCODE_BUTTON_B, KeyEvent.KEYCODE_BUTTON_L1 -> 6;
            case KeyEvent.KEYCODE_BUTTON_X -> 7;
            case KeyEvent.KEYCODE_BUTTON_Y -> 8;
            default -> 0;
        };
        if (key == 0) return super.dispatchKeyEvent(event);
        if (!paused && !expanded && event.getRepeatCount() == 0) action(key, 2, down);
        return true;
    }

    @Override public boolean onGenericMotionEvent(MotionEvent event) {
        if (expanded || dosKeyboard.getVisibility() == View.VISIBLE) return super.onGenericMotionEvent(event);
        if (event.isFromSource(InputDevice.SOURCE_JOYSTICK) && event.getAction() == MotionEvent.ACTION_MOVE) {
            if (canTouch() && dosKeyboard.getVisibility() != View.VISIBLE) {
                float x = event.getAxisValue(MotionEvent.AXIS_HAT_X);
                float y = event.getAxisValue(MotionEvent.AXIS_HAT_Y);
                if (x == 0 && y == 0) {
                    x = event.getAxisValue(MotionEvent.AXIS_X);
                    y = event.getAxisValue(MotionEvent.AXIS_Y);
                }
                analogDirection = NativeDos.direction(x, y, .23f, 1, analogDirection);
                updateControllerDirection();
            }
            return true;
        }
        return super.onGenericMotionEvent(event);
    }

    private void updateControllerDirection() {
        controllerDirection = dpadMask != 0 ? Integer.numberOfTrailingZeros(dpadMask) : analogDirection;
        updateDirection();
    }

    private void message(String message) { Toast.makeText(this, message, Toast.LENGTH_LONG).show(); }
}
