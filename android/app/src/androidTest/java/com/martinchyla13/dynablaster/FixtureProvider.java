package com.martinchyla13.dynablaster;

import android.content.ContentProvider;
import android.content.ContentValues;
import android.database.Cursor;
import android.database.MatrixCursor;
import android.net.Uri;
import android.os.ParcelFileDescriptor;
import android.provider.DocumentsContract.Document;
import java.io.File;
import java.io.FileNotFoundException;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;

public final class FixtureProvider extends ContentProvider {
    @Override public boolean onCreate() { return true; }

    @Override public Cursor query(Uri uri, String[] columns, String where, String[] args, String ordering) {
        MatrixCursor cursor = new MatrixCursor(columns);
        if ("children".equals(uri.getLastPathSegment())) {
            cursor.newRow().add(Document.COLUMN_DOCUMENT_ID, "DYNA.EXE")
                .add(Document.COLUMN_DISPLAY_NAME, "DYNA.EXE")
                .add(Document.COLUMN_MIME_TYPE, "application/octet-stream");
        }
        return cursor;
    }

    @Override public ParcelFileDescriptor openFile(Uri uri, String mode) throws FileNotFoundException {
        String name = uri.getLastPathSegment();
        if ("bomb-fixture.png".equals(name)) {
            File cache = new File(getContext().getCacheDir(), name);
            android.graphics.Bitmap image = android.graphics.Bitmap.createBitmap(
                360, 240, android.graphics.Bitmap.Config.ARGB_8888);
            image.eraseColor(android.graphics.Color.MAGENTA);
            try (var output = new FileOutputStream(cache)) {
                if (!image.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, output))
                    throw new IOException("PNG fixture");
            } catch (IOException error) {
                throw new FileNotFoundException(error.toString());
            }
            return ParcelFileDescriptor.open(cache, ParcelFileDescriptor.MODE_READ_ONLY);
        }
        if (!"DYNA.EXE".equals(name) && !"game.zip".equals(name)) throw new FileNotFoundException();
        File cache = new File(getContext().getCacheDir(), name);
        try (InputStream source = getContext().getAssets().open(name);
                FileOutputStream file = new FileOutputStream(cache)) {
            source.transferTo(file);
        } catch (IOException error) {
            throw new FileNotFoundException(error.toString());
        }
        return ParcelFileDescriptor.open(cache, ParcelFileDescriptor.MODE_READ_ONLY);
    }

    @Override public String getType(Uri uri) {
        return "bomb-fixture.png".equals(uri.getLastPathSegment()) ? "image/png" : "application/octet-stream";
    }
    @Override public Uri insert(Uri uri, ContentValues values) { throw new UnsupportedOperationException(); }
    @Override public int update(Uri uri, ContentValues values, String where, String[] args) { throw new UnsupportedOperationException(); }
    @Override public int delete(Uri uri, String where, String[] args) { throw new UnsupportedOperationException(); }
}
