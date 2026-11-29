package com.martinchyla13.dynablaster;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Rect;
import android.graphics.RectF;
import android.view.MotionEvent;
import android.view.View;

/** Select one grid tile and a clean copy of that tile in a paused frame. */
final class BombTileSelection extends View {
    private final Bitmap frame;
    private final Runnable changed;
    private final RectF picture = new RectF(), outline = new RectF();
    private final Paint border = new Paint();
    final Rect bomb = new Rect(), empty = new Rect();
    private int startX, startY;
    private boolean selecting;

    BombTileSelection(Context context, Bitmap frame, Runnable changed) {
        super(context);
        this.frame = frame;
        this.changed = changed;
        border.setStyle(Paint.Style.STROKE);
        border.setStrokeWidth(3);
        setContentDescription("Výběr políčka bomby");
    }

    @Override protected void onDraw(Canvas canvas) {
        float scale = Math.min((float) getWidth() / frame.getWidth(), (float) getHeight() / frame.getHeight());
        float width = frame.getWidth() * scale, height = frame.getHeight() * scale;
        picture.set((getWidth() - width) / 2, (getHeight() - height) / 2,
            (getWidth() + width) / 2, (getHeight() + height) / 2);
        canvas.drawBitmap(frame, null, picture, null);
        drawTile(canvas, bomb, 0xffffdd43);
        drawTile(canvas, empty, 0xff56edf7);
    }

    private void drawTile(Canvas canvas, Rect tile, int color) {
        if (tile.isEmpty()) return;
        float scale = picture.width() / frame.getWidth();
        outline.set(picture.left + tile.left * scale, picture.top + tile.top * scale,
            picture.left + tile.right * scale, picture.top + tile.bottom * scale);
        border.setColor(color);
        canvas.drawRect(outline, border);
    }

    @Override public boolean onTouchEvent(MotionEvent event) {
        if (picture.isEmpty()) return false;
        int x = Math.max(0, Math.min(frame.getWidth(),
            Math.round((event.getX() - picture.left) * frame.getWidth() / picture.width())));
        int y = Math.max(0, Math.min(frame.getHeight(),
            Math.round((event.getY() - picture.top) * frame.getHeight() / picture.height())));
        switch (event.getActionMasked()) {
            case MotionEvent.ACTION_DOWN:
                selecting = !BombSprites.validSize(bomb.width(), bomb.height()) || !empty.isEmpty();
                startX = x;
                startY = y;
                if (selecting) { bomb.setEmpty(); empty.setEmpty(); }
                return true;
            case MotionEvent.ACTION_MOVE:
            case MotionEvent.ACTION_UP:
                if (selecting) {
                    bomb.set(Math.min(startX, x), Math.min(startY, y), Math.max(startX, x), Math.max(startY, y));
                } else if (event.getActionMasked() == MotionEvent.ACTION_UP) {
                    int col = Math.floorDiv(x - bomb.left, bomb.width());
                    int row = Math.floorDiv(y - bomb.top, bomb.height());
                    int left = bomb.left + col * bomb.width(), top = bomb.top + row * bomb.height();
                    int right = left + bomb.width(), bottom = top + bomb.height();
                    if (left >= 0 && top >= 0 && right <= frame.getWidth() && bottom <= frame.getHeight())
                        empty.set(left, top, right, bottom);
                }
                invalidate();
                if (event.getActionMasked() == MotionEvent.ACTION_UP) changed.run();
                return true;
            default:
                return true;
        }
    }
}
