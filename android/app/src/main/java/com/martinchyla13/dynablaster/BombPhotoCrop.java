package com.martinchyla13.dynablaster;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.BitmapShader;
import android.graphics.Canvas;
import android.graphics.Matrix;
import android.graphics.Paint;
import android.graphics.Shader;
import android.view.MotionEvent;
import android.view.ScaleGestureDetector;
import android.view.View;

final class BombPhotoCrop extends View {
    static final int OUTPUT_SIZE = 256;
    private final Bitmap photo;
    private final Paint image = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.FILTER_BITMAP_FLAG);
    private final BitmapShader shader;
    private final Matrix matrix = new Matrix();
    private final ScaleGestureDetector pinch;
    // The crop aperture spans -0.5 to +0.5 around its center.
    private float zoom = 1, x, y, lastX, lastY;
    private int pointer = -1;

    BombPhotoCrop(Context context, Bitmap photo) {
        super(context);
        this.photo = photo;
        shader = new BitmapShader(photo, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP);
        image.setShader(shader);
        setContentDescription("Kruhový náhled fotografie bomby");
        pinch = new ScaleGestureDetector(context, new ScaleGestureDetector.SimpleOnScaleGestureListener() {
            @Override public boolean onScale(ScaleGestureDetector detector) {
                float next = Math.max(1, Math.min(6, zoom * detector.getScaleFactor()));
                float fx = (detector.getFocusX() - getWidth() / 2f) / diameter();
                float fy = (detector.getFocusY() - getHeight() / 2f) / diameter();
                float ratio = next / zoom;
                x = fx + (x - fx) * ratio;
                y = fy + (y - fy) * ratio;
                zoom = next;
                constrain();
                invalidate();
                return true;
            }
        });
    }

    private float diameter() { return Math.max(1, Math.min(getWidth(), getHeight()) - 8); }

    private float scale() { return zoom / Math.min(photo.getWidth(), photo.getHeight()); }

    private void constrain() {
        float scale = scale();
        float limitX = Math.max(0, (photo.getWidth() * scale - 1) / 2);
        float limitY = Math.max(0, (photo.getHeight() * scale - 1) / 2);
        x = Math.max(-limitX, Math.min(limitX, x));
        y = Math.max(-limitY, Math.min(limitY, y));
    }

    private void drawCrop(Canvas canvas, float centerX, float centerY, float size) {
        float scale = scale() * size;
        matrix.setScale(scale, scale);
        matrix.postTranslate(centerX + x * size - photo.getWidth() * scale / 2,
            centerY + y * size - photo.getHeight() * scale / 2);
        shader.setLocalMatrix(matrix);
        canvas.drawCircle(centerX, centerY, size / 2, image);
    }

    @Override protected void onDraw(Canvas canvas) {
        drawCrop(canvas, getWidth() / 2f, getHeight() / 2f, diameter());
    }

    Bitmap render() {
        Bitmap result = Bitmap.createBitmap(OUTPUT_SIZE, OUTPUT_SIZE, Bitmap.Config.ARGB_8888);
        drawCrop(new Canvas(result), OUTPUT_SIZE / 2f, OUTPUT_SIZE / 2f, OUTPUT_SIZE);
        return result;
    }

    @Override public boolean onTouchEvent(MotionEvent event) {
        pinch.onTouchEvent(event);
        switch (event.getActionMasked()) {
            case MotionEvent.ACTION_DOWN:
                getParent().requestDisallowInterceptTouchEvent(true);
                pointer = event.getPointerId(0);
                lastX = event.getX();
                lastY = event.getY();
                break;
            case MotionEvent.ACTION_MOVE:
                int index = event.findPointerIndex(pointer);
                if (index >= 0) {
                    float nextX = event.getX(index), nextY = event.getY(index);
                    if (!pinch.isInProgress() && event.getPointerCount() == 1) {
                        x += (nextX - lastX) / diameter();
                        y += (nextY - lastY) / diameter();
                        constrain();
                        invalidate();
                    }
                    lastX = nextX;
                    lastY = nextY;
                }
                break;
            case MotionEvent.ACTION_POINTER_UP:
                int remaining = event.getActionIndex() == 0 ? 1 : 0;
                pointer = event.getPointerId(remaining);
                lastX = event.getX(remaining);
                lastY = event.getY(remaining);
                break;
            case MotionEvent.ACTION_UP:
            case MotionEvent.ACTION_CANCEL:
                getParent().requestDisallowInterceptTouchEvent(false);
                pointer = -1;
                break;
            default:
                break;
        }
        return true;
    }
}
