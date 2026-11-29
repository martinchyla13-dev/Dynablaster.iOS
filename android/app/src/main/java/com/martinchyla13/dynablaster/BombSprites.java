package com.martinchyla13.dynablaster;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Rect;
import android.util.AtomicFile;
import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.io.File;
import java.io.IOException;
import java.util.ArrayList;
import java.util.List;

/** Conservative tile comparisons in the host framebuffer. Guest memory is untouched. */
final class BombSprites {
    private static final int FORMAT = 0x44594231;
    private static final int MAX_SAMPLES = 8;
    private final AtomicFile file;
    private final List<Sample> samples = new ArrayList<>();

    static final class Sample {
        final int width, height, frameWidth, frameHeight, gridX, gridY;
        final int[] bomb, empty;
        final int anchor;
        final Rect sprite;

        Sample(int width, int height, int frameWidth, int frameHeight, int gridX, int gridY,
                int[] bomb, int[] empty) {
            this.width = width;
            this.height = height;
            this.frameWidth = frameWidth;
            this.frameHeight = frameHeight;
            this.gridX = gridX;
            this.gridY = gridY;
            this.bomb = bomb;
            this.empty = empty;
            int changed = 0, first = -1;
            int left = width, top = height, right = 0, bottom = 0;
            for (int i = 0; i < bomb.length; i++) {
                if (nearColor(bomb[i], empty[i])) continue;
                int x = i % width, y = i / width;
                if (x == 0 || x == width - 1 || y == 0 || y == height - 1)
                    throw new IllegalArgumentException("Okraje políček musí být stejné.");
                if (first < 0) first = i;
                left = Math.min(left, x);
                top = Math.min(top, y);
                right = Math.max(right, x + 1);
                bottom = Math.max(bottom, y + 1);
                changed++;
            }
            if (changed < 8) throw new IllegalArgumentException("Ve vzorku není dost odlišných pixelů.");
            anchor = first;
            sprite = new Rect(left, top, right, bottom);
        }
    }

    BombSprites(Context context) {
        file = new AtomicFile(new File(context.getFilesDir(), "bomb-tiles.bin"));
        try (var input = new DataInputStream(file.openRead())) {
            if (input.readInt() != FORMAT) return;
            int count = input.readInt();
            if (count < 0 || count > MAX_SAMPLES) return;
            for (int i = 0; i < count; i++) {
                int width = input.readInt(), height = input.readInt();
                int fw = input.readInt(), fh = input.readInt();
                int x = input.readInt(), y = input.readInt();
                if (!validSize(width, height) || width > fw || height > fh ||
                        x < 0 || x >= width || y < 0 || y >= height)
                    throw new IOException("Neplatné rozměry vzorku");
                int[] bomb = new int[width * height], empty = new int[bomb.length];
                for (int j = 0; j < bomb.length; j++) bomb[j] = input.readInt();
                for (int j = 0; j < empty.length; j++) empty[j] = input.readInt();
                samples.add(new Sample(width, height, fw, fh, x, y, bomb, empty));
            }
        } catch (IOException | IllegalArgumentException error) {
            samples.clear();
        }
    }

    static boolean validSize(int width, int height) {
        return width >= 8 && height >= 8 && width <= 40 && height <= 40;
    }

    BombTileSelection.Grid gridFor(Bitmap frame) {
        for (Sample sample : samples)
            if (sample.frameWidth == frame.getWidth() && sample.frameHeight == frame.getHeight())
                return new BombTileSelection.Grid(sample.width, sample.height, sample.gridX, sample.gridY);
        return null;
    }

    static boolean nearColor(int a, int b) {
        return a == b || (Math.abs((a >> 16 & 255) - (b >> 16 & 255)) <= 4
            && Math.abs((a >> 8 & 255) - (b >> 8 & 255)) <= 4
            && Math.abs((a & 255) - (b & 255)) <= 4);
    }

    int count() { return samples.size(); }
    boolean canAdd() { return count() < MAX_SAMPLES; }

    void clear() {
        file.delete();
        samples.clear();
    }

    void add(Bitmap frame, Rect bomb, Rect empty) throws IOException {
        if (!canAdd()) throw new IllegalArgumentException("Lze uložit nejvýše osm stavů bomby.");
        int width = bomb.width(), height = bomb.height();
        if (!validSize(width, height) || empty.width() != width || empty.height() != height ||
                Rect.intersects(bomb, empty)) throw new IllegalArgumentException("Vyber dvě různá políčka stejné velikosti.");
        int[] foreground = new int[width * height], background = new int[foreground.length];
        frame.getPixels(foreground, 0, width, bomb.left, bomb.top, width, height);
        frame.getPixels(background, 0, width, empty.left, empty.top, width, height);
        Sample sample = new Sample(width, height, frame.getWidth(), frame.getHeight(),
            bomb.left % width, bomb.top % height, foreground, background);
        for (Sample previous : samples) {
            if (previous.frameWidth != sample.frameWidth || previous.frameHeight != sample.frameHeight) continue;
            if (previous.width != width || previous.height != height ||
                    previous.gridX != sample.gridX || previous.gridY != sample.gridY)
                throw new IllegalArgumentException("Zachovej stejnou velikost a zarovnání políček.");
            if (java.util.Arrays.equals(previous.bomb, sample.bomb))
                throw new IllegalArgumentException("Tento stav už je uložený.");
        }
        samples.add(sample);
        try {
            save();
        } catch (IOException error) {
            samples.remove(samples.size() - 1);
            throw error;
        }
    }

    private void save() throws IOException {
        var stream = file.startWrite();
        try {
            var output = new DataOutputStream(stream);
            output.writeInt(FORMAT);
            output.writeInt(samples.size());
            for (Sample sample : samples) {
                output.writeInt(sample.width);
                output.writeInt(sample.height);
                output.writeInt(sample.frameWidth);
                output.writeInt(sample.frameHeight);
                output.writeInt(sample.gridX);
                output.writeInt(sample.gridY);
                for (int pixel : sample.bomb) output.writeInt(pixel);
                for (int pixel : sample.empty) output.writeInt(pixel);
            }
            output.flush();
            file.finishWrite(stream);
        } catch (IOException error) {
            file.failWrite(stream);
            throw error;
        }
    }

    int replace(int[] pixels, int width, int height, Rect[] matched) {
        int count = 0;
        for (int index = 0; index < samples.size(); index++) {
            Sample sample = samples.get(index);
            if (sample.frameWidth != width || sample.frameHeight != height) continue;
            int anchorX = sample.anchor % sample.width, anchorY = sample.anchor / sample.width;
            for (int y = sample.gridY; y + sample.height <= height; y += sample.height) {
                for (int x = sample.gridX; x + sample.width <= width; x += sample.width) {
                    int offset = y * width + x;
                    if (!nearColor(pixels[offset + anchorY * width + anchorX], sample.bomb[sample.anchor]) ||
                            !matches(pixels, width, offset, sample)) continue;
                    for (int row = 0; row < sample.height; row++)
                        System.arraycopy(sample.empty, row * sample.width, pixels,
                            offset + row * width, sample.width);
                    matched[count++].set(x + sample.sprite.left, y + sample.sprite.top,
                        x + sample.sprite.right, y + sample.sprite.bottom);
                    if (count == matched.length) return count;
                }
            }
        }
        return count;
    }

    private static boolean matches(int[] pixels, int stride, int offset, Sample sample) {
        for (int row = 0; row < sample.height; row++)
            for (int x = 0; x < sample.width; x++)
                if (!nearColor(pixels[offset + row * stride + x], sample.bomb[row * sample.width + x]))
                    return false;
        return true;
    }
}
