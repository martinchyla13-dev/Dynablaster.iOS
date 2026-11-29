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

    @Override public String getType(Uri uri) { return "application/octet-stream"; }
    @Override public Uri insert(Uri uri, ContentValues values) { throw new UnsupportedOperationException(); }
    @Override public int update(Uri uri, ContentValues values, String where, String[] args) { throw new UnsupportedOperationException(); }
    @Override public int delete(Uri uri, String where, String[] args) { throw new UnsupportedOperationException(); }
}
