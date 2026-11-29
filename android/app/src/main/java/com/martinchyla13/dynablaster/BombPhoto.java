package com.martinchyla13.dynablaster;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.ImageDecoder;
import android.net.Uri;
import android.util.AtomicFile;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;

final class BombPhoto {
    private final AtomicFile file;

    BombPhoto(Context context) {
        file = new AtomicFile(new File(context.getFilesDir(), "bomb-photo.png"));
    }

    static Bitmap decode(Context context, Uri uri) throws IOException {
        return ImageDecoder.decodeBitmap(ImageDecoder.createSource(context.getContentResolver(), uri),
            (decoder, info, source) -> {
                decoder.setAllocator(ImageDecoder.ALLOCATOR_SOFTWARE);
                int width = info.getSize().getWidth(), height = info.getSize().getHeight();
                double factor = Math.min(1.0, 1536.0 / Math.max(width, height));
                decoder.setTargetSize(Math.max(1, (int) (width * factor)),
                    Math.max(1, (int) (height * factor)));
            });
    }

    Bitmap load() {
        try (var input = file.openRead()) {
            return BitmapFactory.decodeStream(input);
        } catch (IOException error) {
            return null;
        }
    }

    void save(Bitmap photo) throws IOException {
        FileOutputStream output = file.startWrite();
        try {
            if (!photo.compress(Bitmap.CompressFormat.PNG, 100, output))
                throw new IOException("Nepodařilo se zakódovat PNG");
            file.finishWrite(output);
        } catch (IOException | RuntimeException error) {
            file.failWrite(output);
            throw error;
        }
    }

    void remove() { file.delete(); }
}
