package com.martinchyla13.dynablaster;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Rect;
import android.graphics.RectF;
import android.view.MotionEvent;
import android.view.ScaleGestureDetector;
import android.view.View;
import android.view.ViewConfiguration;

/** One tap per tile. Pinch changes scale; dragging scrolls the snapshot. */
final class BombTileSelection extends View {
    record Grid(int width, int height, int x, int y) {}

    private final Bitmap frame;
    private final int[] pixels;
    private final Runnable changed;
    private final RectF picture = new RectF(), outline = new RectF();
    private final Paint border = new Paint();
    private final ScaleGestureDetector pinch;
    private final int slop;
    final Rect bomb = new Rect(), empty = new Rect();
    private Grid grid;
    private final boolean fixedGrid;
    private int bombX = -1, bombY, emptyX = -1, emptyY;
    private float zoom = 1, panX, panY, downX, downY, lastX, lastY;
    private boolean moved;

    BombTileSelection(Context context, Bitmap frame, Grid learned, Runnable changed) {
        super(context);
        this.frame = frame;
        this.changed = changed;
        pixels = new int[frame.getWidth() * frame.getHeight()];
        frame.getPixels(pixels, 0, frame.getWidth(), 0, 0, frame.getWidth(), frame.getHeight());
        fixedGrid = learned != null;
        grid = fixedGrid ? learned : new Grid(estimate(true), estimate(false), 0, 0);
        slop = ViewConfiguration.get(context).getScaledTouchSlop();
        border.setStyle(Paint.Style.STROKE);
        border.setStrokeWidth(3 * getResources().getDisplayMetrics().density);
        setContentDescription("Herní mapa. Klepnutím vyber políčko, tažením posuň mapu.");
        pinch = new ScaleGestureDetector(context, new ScaleGestureDetector.SimpleOnScaleGestureListener() {
            @Override public boolean onScale(ScaleGestureDetector detector) {
                zoomAt(detector.getScaleFactor(), detector.getFocusX(), detector.getFocusY());
                return true;
            }
        });
        pinch.setQuickScaleEnabled(false);
    }

    private int estimate(boolean horizontal) {
        int width = frame.getWidth(), height = frame.getHeight();
        int best = 16;
        double score = .45;
        for (int step = 8; step <= 32; step++) {
            int hits = 0, edges = 0;
            int dx = horizontal ? step : 0, dy = horizontal ? 0 : step;
            int neighbor = horizontal ? 1 : width;
            for (int y = 12; y + dy + 1 < height; y += 3) {
                for (int x = 3; x + dx + 1 < width; x += 3) {
                    int i = y * width + x, j = i + dy * width + dx;
                    if (pixels[i] == pixels[i + neighbor]) continue;
                    edges++;
                    if (pixels[i] == pixels[j] && pixels[i + neighbor] == pixels[j + neighbor]) hits++;
                }
            }
            double confidence = edges < 32 ? 0 : (double) hits / edges - (step - 8) * .007;
            if (confidence > score) { score = confidence; best = step; }
        }
        return best;
    }

    @Override protected void onDraw(Canvas canvas) {
        updatePicture();
        canvas.drawBitmap(frame, null, picture, null);
        drawTile(canvas, bomb, 0xffffdd43);
        drawTile(canvas, empty, 0xff56edf7);
    }

    private void updatePicture() {
        float fit = Math.min((float) getWidth() / frame.getWidth(), (float) getHeight() / frame.getHeight());
        float width = frame.getWidth() * fit * zoom, height = frame.getHeight() * fit * zoom;
        panX = constrainPan(panX, width, getWidth());
        panY = constrainPan(panY, height, getHeight());
        picture.set((getWidth() - width) / 2 + panX, (getHeight() - height) / 2 + panY,
            (getWidth() + width) / 2 + panX, (getHeight() + height) / 2 + panY);
    }

    private static float constrainPan(float pan, float picture, int view) {
        float range = Math.max(0, (picture - view) / 2);
        return Math.max(-range, Math.min(range, pan));
    }

    private void drawTile(Canvas canvas, Rect tile, int color) {
        if (tile.isEmpty()) return;
        float scale = picture.width() / frame.getWidth();
        outline.set(picture.left + tile.left * scale, picture.top + tile.top * scale,
            picture.left + tile.right * scale, picture.top + tile.bottom * scale);
        border.setColor(color);
        canvas.drawRect(outline, border);
    }

    void zoomBy(float factor) {
        if (bomb.isEmpty()) zoomAt(factor, getWidth() / 2f, getHeight() / 2f);
        else {
            float scale = picture.width() / frame.getWidth();
            zoomAt(factor, picture.left + bomb.exactCenterX() * scale,
                picture.top + bomb.exactCenterY() * scale);
        }
    }

    private void zoomAt(float factor, float x, float y) {
        float newZoom = Math.max(1, Math.min(8, zoom * factor)), ratio = newZoom / zoom;
        panX = (panX + getWidth() / 2f - x) * ratio + x - getWidth() / 2f;
        panY = (panY + getHeight() / 2f - y) * ratio + y - getHeight() / 2f;
        zoom = newZoom;
        invalidate();
    }

    boolean canAdjustGrid() { return !fixedGrid; }
    String gridLabel() { return grid.width + " × " + grid.height; }

    void adjustGrid(int dw, int dh, int dx, int dy) {
        if (fixedGrid) return;
        int w = grid.width + dw, h = grid.height + dh;
        if (!BombSprites.validSize(w, h)) return;
        grid = new Grid(w, h, Math.floorMod(grid.x + dx, w), Math.floorMod(grid.y + dy, h));
        selectTiles();
    }

    void clearSelection() {
        bombX = emptyX = -1;
        selectTiles();
    }

    private void tap(float screenX, float screenY) {
        updatePicture();
        if (!picture.contains(screenX, screenY)) return;
        int x = (int) ((screenX - picture.left) * frame.getWidth() / picture.width());
        int y = (int) ((screenY - picture.top) * frame.getHeight() / picture.height());
        if (bombX < 0 || emptyX >= 0) {
            bombX = x;
            bombY = y;
            emptyX = -1;
            if (!fixedGrid) grid = new Grid(grid.width, grid.height,
                Math.floorMod(x - grid.width / 2, grid.width),
                Math.floorMod(y - grid.height / 2, grid.height));
        } else {
            emptyX = x;
            emptyY = y;
            if (!fixedGrid) fitGridToPair();
        }
        selectTiles();
    }

    /** Find the phase whose tiles share their border, preferring the two tapped centers. */
    private void fitGridToPair() {
        int best = Integer.MAX_VALUE;
        Grid bestGrid = grid;
        Rect a = new Rect(), b = new Rect();
        for (int y = 0; y < grid.height; y++) {
            for (int x = 0; x < grid.width; x++) {
                Grid candidate = new Grid(grid.width, grid.height, x, y);
                snap(bombX, bombY, candidate, a);
                snap(emptyX, emptyY, candidate, b);
                if (a.isEmpty() || b.isEmpty() || a.equals(b)) continue;
                int score = centerError(a, bombX, bombY) + centerError(b, emptyX, emptyY);
                if (score < best && compatible(a, b)) {
                    best = score;
                    bestGrid = candidate;
                }
            }
        }
        grid = bestGrid;
    }

    private static int centerError(Rect tile, int x, int y) {
        int dx = x - tile.centerX(), dy = y - tile.centerY();
        return dx * dx + dy * dy;
    }

    private boolean compatible(Rect a, Rect b) {
        int different = 0, stride = frame.getWidth();
        for (int y = 0; y < a.height(); y++) {
            for (int x = 0; x < a.width(); x++) {
                if (BombSprites.nearColor(pixels[(a.top + y) * stride + a.left + x],
                        pixels[(b.top + y) * stride + b.left + x])) continue;
                if (x == 0 || y == 0 || x == a.width() - 1 || y == a.height() - 1) return false;
                different++;
            }
        }
        return different >= 8 && different <= a.width() * a.height() / 2;
    }

    private void selectTiles() {
        snap(bombX, bombY, grid, bomb);
        snap(emptyX, emptyY, grid, empty);
        invalidate();
        changed.run();
    }

    private void snap(int x, int y, Grid phase, Rect out) {
        out.setEmpty();
        if (x < 0) return;
        int left = phase.x + Math.floorDiv(x - phase.x, phase.width) * phase.width;
        int top = phase.y + Math.floorDiv(y - phase.y, phase.height) * phase.height;
        if (left >= 0 && top >= 0 && left + phase.width <= frame.getWidth()
                && top + phase.height <= frame.getHeight())
            out.set(left, top, left + phase.width, top + phase.height);
    }

    @Override public boolean performClick() { super.performClick(); return true; }

    @Override public boolean onTouchEvent(MotionEvent event) {
        pinch.onTouchEvent(event);
        float x = event.getX(), y = event.getY();
        switch (event.getActionMasked()) {
            case MotionEvent.ACTION_DOWN:
                downX = lastX = x;
                downY = lastY = y;
                moved = false;
                break;
            case MotionEvent.ACTION_POINTER_DOWN:
                moved = true;
                break;
            case MotionEvent.ACTION_POINTER_UP:
                int remaining = event.getActionIndex() == 0 ? 1 : 0;
                lastX = event.getX(remaining);
                lastY = event.getY(remaining);
                break;
            case MotionEvent.ACTION_MOVE:
                if (!moved && Math.hypot(x - downX, y - downY) > slop) moved = true;
                if (moved && event.getPointerCount() == 1 && !pinch.isInProgress()) {
                    panX += x - lastX;
                    panY += y - lastY;
                    invalidate();
                }
                lastX = x;
                lastY = y;
                break;
            case MotionEvent.ACTION_UP:
                if (!moved) { tap(x, y); performClick(); }
                break;
            default:
                break;
        }
        return true;
    }
}
