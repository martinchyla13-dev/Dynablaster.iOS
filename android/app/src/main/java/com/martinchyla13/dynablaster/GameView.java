package com.martinchyla13.dynablaster;

import android.content.SharedPreferences;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.RectF;
import android.graphics.Rect;
import android.util.SparseIntArray;
import android.view.HapticFeedbackConstants;
import android.view.MotionEvent;
import android.view.View;

final class GameView extends View {
    private static final String[] LABELS = {"↑", "←", "↓", "→", "Bomba", "Odpálit", ""};
    private static final int[] KEYS = {3, 1, 4, 2, 5, 6};
    private static final float[][] DEFAULTS = {{.08f,.83f}, {0,1}, {.08f,1}, {.16f,1},
        {1,1}, {1,.77f}, {0,1}};
    private final MainActivity activity;
    private final SharedPreferences prefs;
    private final Paint overlay = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint video = new Paint();
    private final RectF game = new RectF();
    private final RectF[] bounds = new RectF[LABELS.length];
    private final SparseIntArray actions = new SparseIntArray();
    private final int[] size = new int[2];
    private int[] pixels = new int[720 * 480];
    private Bitmap bitmap, bombPhoto, fieldPhoto;
    private BombSprites bombSprites;
    private final Rect[] bombMatches = new Rect[32];
    private int bombMatchCount;
    private final RectF fieldDestination = new RectF();
    private final Paint bombImage = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.FILTER_BITMAP_FLAG);
    private int generation = -1;
    private int stickPointer = -1, direction, editorPointer = -1, editingControl = -1;
    private float originX, originY, offsetX, offsetY, editOffsetX, editOffsetY;
    boolean controlsVisible = true, editing;

    GameView(MainActivity activity, SharedPreferences prefs) {
        super(activity);
        this.activity = activity;
        this.prefs = prefs;
        for (int i = 0; i < bounds.length; i++) bounds[i] = new RectF();
        for (int i = 0; i < bombMatches.length; i++) bombMatches[i] = new Rect();
        setContentDescription("Obraz hry a dotykové ovládání");
    }

    private float dp(float value) {
        return value * getResources().getDisplayMetrics().density;
    }

    private float pref(String key, float fallback) { return prefs.getFloat(key, fallback); }
    private int mode() { return prefs.getInt("mode", 0); }

    void clearFrame() {
        bitmap = null;
        bombMatchCount = 0;
        generation = -1;
        invalidate();
    }

    void clearTouch() {
        stickPointer = editorPointer = editingControl = -1;
        direction = 0;
        offsetX = offsetY = 0;
        actions.clear();
        invalidate();
    }

    private void layoutControls() {
        float width = getWidth(), height = getHeight();
        if (prefs.getBoolean("stretch", true)) {
            game.set(0, 0, width, height);
        } else {
            float w = Math.min(width, height * 4 / 3);
            float h = w * 3 / 4;
            game.set((width - w) / 2, (height - h) / 2, (width + w) / 2, (height + h) / 2);
        }
        for (int i = 0; i < bounds.length; i++) {
            float diameter = i == 4 ? dp(pref("bombSize", 68)) :
                i == 5 ? dp(pref("altSize", 60)) : i == 6 ? dp(pref("stickSize", 112)) : dp(pref("arrowSize", 44));
            float radius = Math.min(diameter / 2, Math.min(width, height) / 2);
            float inset = Math.min(radius + dp(4), Math.min(width, height) / 2);
            float x = inset + pref("x" + i, DEFAULTS[i][0]) * (width - inset * 2);
            float y = inset + pref("y" + i, DEFAULTS[i][1]) * (height - inset * 2);
            bounds[i].set(x - radius, y - radius, x + radius, y + radius);
        }
    }

    @Override protected void onDraw(Canvas canvas) {
        super.onDraw(canvas);
        layoutControls();
        if (activity.sessionActive()) {
            int next = NativeDos.frame(generation, size, pixels);
            if (next == generation && (long) size[0] * size[1] > pixels.length) {
                pixels = new int[size[0] * size[1]];
                next = NativeDos.frame(generation, size, pixels);
            }
            if (next != generation) {
                if (bitmap == null || bitmap.getWidth() != size[0] || bitmap.getHeight() != size[1]) {
                    bitmap = Bitmap.createBitmap(size[0], size[1], Bitmap.Config.ARGB_8888);
                    bitmap.setHasAlpha(false);
                }
                bombMatchCount = fieldPhoto == null ? 0
                    : bombSprites.replace(pixels, size[0], size[1], bombMatches);
                bitmap.setPixels(pixels, 0, size[0], 0, 0, size[0], size[1]);
                generation = next;
                activity.frameAvailable();
            }
            if (!activity.isSuspended()) postInvalidateOnAnimation();
        }
        if (bitmap != null) {
            canvas.drawBitmap(bitmap, null, game, video);
            drawFieldBombs(canvas);
        }
        if (editing || (activity.sessionActive() && controlsVisible)) drawControls(canvas);
    }

    void setBombPhoto(Bitmap photo) {
        bombPhoto = photo;
        invalidate();
    }

    void setFieldBombPhoto(Bitmap photo, BombSprites samples) {
        fieldPhoto = photo;
        bombSprites = samples;
        bombMatchCount = 0;
        generation = -1;
        invalidate();
    }

    Bitmap captureRawFrame() {
        if (bitmap == null || bitmap.getWidth() > 640 || bitmap.getHeight() > 480) return null;
        int width = bitmap.getWidth(), height = bitmap.getHeight();
        int[] dimensions = new int[2], raw = new int[width * height];
        if (NativeDos.frame(-1, dimensions, raw) < 0 ||
            dimensions[0] != width || dimensions[1] != height) return null;
        return Bitmap.createBitmap(raw, width, height, Bitmap.Config.ARGB_8888);
    }

    private void drawFieldBombs(Canvas canvas) {
        if (fieldPhoto == null || bombMatchCount == 0) return;
        float sx = game.width() / bitmap.getWidth(), sy = game.height() / bitmap.getHeight();
        bombImage.setAlpha(255);
        for (int i = 0; i < bombMatchCount; i++) {
            Rect tile = bombMatches[i];
            float x = game.left + tile.exactCenterX() * sx;
            float y = game.top + tile.exactCenterY() * sy;
            float r = .46f * Math.min(tile.width() * sx, tile.height() * sy);
            fieldDestination.set(x - r, y - r, x + r, y + r);
            canvas.drawBitmap(fieldPhoto, null, fieldDestination, bombImage);
        }
    }

    private void drawControls(Canvas canvas) {
        int mode = mode();
        for (int i = mode == 2 ? 0 : 4; i < 6; i++) {
            float alpha = i == 4 ? pref("bombAlpha", .35f) : i == 5 ? pref("altAlpha", .35f) : pref("arrowAlpha", .35f);
            RectF b = bounds[i];
            if (i == 4 && bombPhoto != null) {
                bombImage.setAlpha(Math.round(255 * (editing ? Math.max(alpha, .6f) : alpha)));
                canvas.drawBitmap(bombPhoto, null, b, bombImage);
            } else {
                circle(canvas, b.centerX(), b.centerY(), b.width() / 2, alpha, LABELS[i],
                    i == 4 ? 0xffa63b21 : 0xff2e526b);
            }
        }
        if (mode != 2 && (editing || mode == 1 || stickPointer >= 0)) {
            RectF b = bounds[6];
            float x = mode == 0 && !editing ? originX : b.centerX();
            float y = mode == 0 && !editing ? originY : b.centerY();
            float radius = b.width() / 2;
            float alpha = pref("stickAlpha", .35f);
            circle(canvas, x, y, radius, alpha, editing ? "Páčka" : "", 0xff1f1f1f);
            overlay.setColor(Color.WHITE);
            overlay.setAlpha(Math.round(alpha * 255));
            overlay.setStyle(Paint.Style.STROKE);
            overlay.setStrokeWidth(dp(1));
            canvas.drawCircle(x, y, radius, overlay);
            overlay.setStyle(Paint.Style.FILL);
            float distance = (float) Math.hypot(offsetX, offsetY);
            float max = radius * .60f * pref("travel", .9f);
            float factor = distance > max ? max / distance : 1;
            circle(canvas, x + offsetX * factor, y + offsetY * factor, radius * .42f,
                alpha, "", 0xff54c2bd);
        }
    }

    private void circle(Canvas canvas, float x, float y, float radius, float alpha, String label, int color) {
        int opacity = Math.round(255 * (editing ? Math.max(alpha, .6f) : alpha));
        overlay.setColor(color);
        overlay.setAlpha(opacity);
        canvas.drawCircle(x, y, radius, overlay);
        overlay.setColor(Color.WHITE);
        overlay.setAlpha(opacity);
        overlay.setTextSize(dp(label.length() == 1 ? 20 : 11));
        overlay.setTextAlign(Paint.Align.CENTER);
        canvas.drawText(label, x, y - (overlay.ascent() + overlay.descent()) / 2, overlay);
    }

    private boolean inFloatingZone(float x, float y) {
        return x >= game.left && x < game.left + game.width() * pref("zone", .48f)
            && y >= game.top + dp(38) && y < game.bottom - dp(8);
    }

    @Override public boolean onTouchEvent(MotionEvent event) {
        if (editing) return edit(event);
        if (!activity.canTouch() || !controlsVisible) return false;
        int index = event.getActionIndex();
        int pointer = event.getPointerId(index);
        float x = event.getX(index), y = event.getY(index);
        switch (event.getActionMasked()) {
            case MotionEvent.ACTION_DOWN:
            case MotionEvent.ACTION_POINTER_DOWN:
                int action = actionAt(x, y);
                if (action != 0) {
                    actions.put(pointer, action);
                    activity.touchAction(action, true);
                    if (action == 5 && pref("haptics", .35f) > 0)
                        performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP);
                    return true;
                }
                if (stickPointer == -1) beginMovement(pointer, x, y);
                return true;
            case MotionEvent.ACTION_MOVE:
                int stickIndex = event.findPointerIndex(stickPointer);
                if (stickIndex >= 0) updateMovement(event.getX(stickIndex), event.getY(stickIndex));
                return true;
            case MotionEvent.ACTION_UP:
            case MotionEvent.ACTION_POINTER_UP:
                if (pointer == stickPointer) {
                    stickPointer = -1;
                    offsetX = offsetY = 0;
                    changeDirection(0);
                }
                int key = actions.get(pointer);
                actions.delete(pointer);
                if (key != 0 && actions.indexOfValue(key) < 0) activity.touchAction(key, false);
                invalidate();
                return true;
            case MotionEvent.ACTION_CANCEL:
                activity.clearInput();
                return true;
            default:
                return true;
        }
    }

    private int actionAt(float x, float y) {
        int closest = 0;
        double distance = Double.POSITIVE_INFINITY;
        for (int i = 4; i < 6; i++) {
            RectF button = bounds[i];
            if (!button.contains(x, y)) continue;
            double candidate = Math.hypot(x - button.centerX(), y - button.centerY());
            if (candidate < distance) {
                closest = KEYS[i];
                distance = candidate;
            }
        }
        return closest;
    }

    private void beginMovement(int pointer, float x, float y) {
        int mode = mode();
        if (mode == 0 && inFloatingZone(x, y)) {
            originX = x;
            originY = y;
        } else if (mode == 1 && bounds[6].contains(x, y)) {
            originX = bounds[6].centerX();
            originY = bounds[6].centerY();
        } else if (mode != 2 || arrow(x, y) == 0) {
            return;
        }
        stickPointer = pointer;
        updateMovement(x, y);
    }

    private int arrow(float x, float y) {
        for (int i = 0; i < 4; i++) if (bounds[i].contains(x, y)) return KEYS[i];
        return 0;
    }

    private void updateMovement(float x, float y) {
        offsetX = x - originX;
        offsetY = y - originY;
        changeDirection(mode() == 2 ? arrow(x, y) : NativeDos.direction(offsetX, offsetY,
            dp(pref("dead", 12)), pref("gain", 1), direction));
        invalidate();
    }

    private void changeDirection(int next) {
        if (next != direction) {
            direction = next;
            activity.touchDirection(next);
        }
    }

    private boolean edit(MotionEvent event) {
        int action = event.getActionMasked();
        int index = event.getActionIndex();
        if (action == MotionEvent.ACTION_DOWN) {
            float x = event.getX(), y = event.getY();
            for (int i = bounds.length - 1; i >= 0; i--) {
                if ((i < 4 && mode() != 2) || (i == 6 && mode() != 1)) continue;
                if (bounds[i].contains(x, y)) {
                    editorPointer = event.getPointerId(index);
                    editingControl = i;
                    editOffsetX = bounds[i].centerX() - x;
                    editOffsetY = bounds[i].centerY() - y;
                    break;
                }
            }
        } else if (action == MotionEvent.ACTION_MOVE && editingControl >= 0) {
            int pointer = event.findPointerIndex(editorPointer);
            if (pointer >= 0) {
                int i = editingControl;
                float radius = bounds[i].width() / 2 + dp(4);
                prefs.edit().putFloat("x" + i, normalized(event.getX(pointer) + editOffsetX, radius, getWidth()))
                    .putFloat("y" + i, normalized(event.getY(pointer) + editOffsetY, radius, getHeight())).apply();
                invalidate();
            }
        } else if (action == MotionEvent.ACTION_CANCEL || (action == MotionEvent.ACTION_UP
                || action == MotionEvent.ACTION_POINTER_UP) && event.getPointerId(index) == editorPointer) {
            editingControl = editorPointer = -1;
        }
        return true;
    }

    private static float normalized(float position, float radius, float length) {
        return Math.max(0, Math.min(1, (position - radius) / Math.max(1, length - radius * 2)));
    }

}
