package com.martinchyla13.dynablaster;

import android.content.ContentResolver;
import android.content.Context;
import android.database.Cursor;
import android.net.Uri;
import android.provider.DocumentsContract;
import android.provider.DocumentsContract.Document;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.util.HashSet;
import java.util.Locale;
import java.util.Set;
import java.util.zip.ZipEntry;
import java.util.zip.ZipInputStream;

final class GameFiles {
    private static final long MAX_BYTES = 512L * 1024 * 1024;
    private static final int MAX_ITEMS = 16384;
    private final ContentResolver resolver;
    private final File active, pending, previous;
    private final byte[] buffer = new byte[32768];
    private long bytes;
    private int count;

    GameFiles(Context context) {
        resolver = context.getContentResolver();
        active = new File(context.getFilesDir(), "game");
        pending = new File(context.getFilesDir(), "import");
        previous = new File(context.getFilesDir(), "previous");
    }

    File installed() {
        if (!active.exists() && previous.isDirectory()) previous.renameTo(active);
        return active.isDirectory() ? active : null;
    }

    File install(Uri uri, boolean tree) throws IOException {
        installed();
        remove(pending);
        if (!pending.mkdir()) throw new IOException("Nelze vytvořit složku importu.");
        try {
            if (tree) copyTree(uri, DocumentsContract.getTreeDocumentId(uri), pending, 0);
            else copyZip(uri);
            File root = findGame(pending, 0);
            if (root == null) throw new IOException("V importu chybí soubor DYNA.EXE.");
            remove(previous);
            if (active.exists() && !active.renameTo(previous))
                throw new IOException("Nelze připravit výměnu hry.");
            if (!root.renameTo(active)) {
                previous.renameTo(active);
                throw new IOException("Nelze uložit hru.");
            }
            remove(previous);
            return active;
        } finally {
            remove(pending);
        }
    }

    private void copyTree(Uri tree, String id, File directory, int depth) throws IOException {
        if (depth > 24) throw new IOException("Příliš hluboká struktura složek.");
        Uri children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, id);
        String[] columns = {Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME, Document.COLUMN_MIME_TYPE};
        Set<String> names = new HashSet<>();
        try (Cursor cursor = resolver.query(children, columns, null, null, null)) {
            if (cursor == null) throw new IOException("Složku nelze přečíst.");
            while (cursor.moveToNext()) {
                countEntry();
                String name = cursor.getString(1);
                if (!names.add(name.toUpperCase(Locale.ROOT)))
                    throw new IOException("Duplicitní jméno souboru nebo složky.");
                File child = child(directory, name);
                String childId = cursor.getString(0);
                if (Document.MIME_TYPE_DIR.equals(cursor.getString(2))) {
                    makeDirectory(child);
                    copyTree(tree, childId, child, depth + 1);
                } else {
                    Uri document = DocumentsContract.buildDocumentUriUsingTree(tree, childId);
                    try (InputStream source = open(document)) { copyFile(source, child); }
                }
            }
        }
    }

    private void copyZip(Uri uri) throws IOException {
        Set<String> files = new HashSet<>();
        try (ZipInputStream archive = new ZipInputStream(open(uri))) {
            for (ZipEntry entry; (entry = archive.getNextEntry()) != null; archive.closeEntry()) {
                countEntry();
                String name = entry.getName();
                if (entry.isDirectory()) name = name.substring(0, name.length() - 1);
                String[] segments = name.split("/", -1);
                if (segments.length > 24) throw new IOException("Příliš hluboká struktura ZIP archivu.");
                File dest = pending;
                for (int i = 0; i < segments.length; i++) {
                    dest = child(dest, segments[i]);
                    if (i < segments.length - 1 || entry.isDirectory()) makeDirectory(dest);
                }
                if (!entry.isDirectory()) {
                    if (!files.add(name.toUpperCase(Locale.ROOT)))
                        throw new IOException("Duplicitní soubor v ZIP archivu.");
                    copyFile(archive, dest);
                } else if (archive.read() != -1) {
                    throw new IOException("Neplatná složka v ZIP archivu.");
                }
            }
        }
    }

    private static File child(File parent, String name) throws IOException {
        if (name == null || name.isEmpty() || name.equals(".") || name.equals("..")
                || name.indexOf('/') >= 0 || name.indexOf('\\') >= 0
                || name.indexOf(':') >= 0 || name.indexOf(0) >= 0)
            throw new IOException("Neplatný název v importu.");
        return new File(parent, name);
    }

    private InputStream open(Uri uri) throws IOException {
        InputStream stream = resolver.openInputStream(uri);
        if (stream == null) throw new IOException("Soubor nelze otevřít.");
        return stream;
    }

    private void countEntry() throws IOException {
        if (++count > MAX_ITEMS) throw new IOException("V importu je příliš mnoho položek.");
    }

    private void copyFile(InputStream source, File dest) throws IOException {
        if (!dest.createNewFile()) throw new IOException("Duplicitní položka v importu.");
        try (FileOutputStream output = new FileOutputStream(dest)) {
            for (int length; (length = source.read(buffer)) != -1;) {
                bytes += length;
                if (bytes > MAX_BYTES) throw new IOException("Import překročil velikost 512 MB.");
                output.write(buffer, 0, length);
            }
        }
    }

    private static void makeDirectory(File file) throws IOException {
        if (!file.isDirectory() && !file.mkdir()) throw new IOException("Nelze vytvořit složku.");
    }

    private static File findGame(File directory, int depth) throws IOException {
        File[] children = directory.listFiles();
        if (children == null || depth > 24) return null;
        for (File child : children)
            if (child.isFile() && child.length() > 0 && "DYNA.EXE".equalsIgnoreCase(child.getName()))
                return directory;
        File result = null;
        for (File child : children) {
            if (child.isDirectory()) {
                File found = findGame(child, depth + 1);
                if (found != null && result != null)
                    throw new IOException("Import obsahuje více složek se souborem DYNA.EXE.");
                if (found != null) result = found;
            }
        }
        return result;
    }

    private static void remove(File path) {
        File[] children = path.listFiles();
        if (children != null) for (File child : children) remove(child);
        path.delete();
    }
}
