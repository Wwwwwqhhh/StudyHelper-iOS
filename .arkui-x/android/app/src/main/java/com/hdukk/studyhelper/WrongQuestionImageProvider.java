package com.hdukk.studyhelper;

import android.content.ContentProvider;
import android.content.ContentValues;
import android.database.Cursor;
import android.database.MatrixCursor;
import android.net.Uri;
import android.os.ParcelFileDescriptor;
import android.provider.OpenableColumns;
import java.io.File;
import java.io.FileNotFoundException;
import java.io.IOException;


public final class WrongQuestionImageProvider extends ContentProvider {
    static File root(android.content.Context context) { return new File(context.getFilesDir(), "files/wrong-question-images"); }
    static File image(android.content.Context context, String name) throws IOException {
        if (name == null || !name.matches("image-[A-Za-z0-9-]+\\.(jpg|png|webp|gif|heic)")) throw new IOException("Invalid image name");
        File root = root(context).getCanonicalFile();
        if (!root.isDirectory() && !root.mkdirs()) throw new IOException("Image directory unavailable");
        File file = new File(root, name).getCanonicalFile();
        if (!file.getParentFile().equals(root)) throw new IOException("Invalid image path");
        return file;
    }
    @Override public boolean onCreate() { return true; }
    @Override public String getType(Uri uri) { return "image/jpeg"; }
    @Override public ParcelFileDescriptor openFile(Uri uri,String mode) throws FileNotFoundException {
        try { return ParcelFileDescriptor.open(image(getContext(),uri.getLastPathSegment()),ParcelFileDescriptor.parseMode(mode)); }
        catch(IOException error) { throw new FileNotFoundException("Image unavailable"); }
    }
    @Override public Cursor query(Uri uri,String[] projection,String selection,String[] args,String sort) {
        MatrixCursor cursor = new MatrixCursor(new String[]{OpenableColumns.DISPLAY_NAME,OpenableColumns.SIZE});
        try { File file=image(getContext(),uri.getLastPathSegment());cursor.addRow(new Object[]{file.getName(),file.length()}); } catch(IOException ignored) {}
        return cursor;
    }
    @Override public Uri insert(Uri uri,ContentValues values) { throw new UnsupportedOperationException(); }
    @Override public int update(Uri uri,ContentValues values,String s,String[] a) { return 0; }
    @Override public int delete(Uri uri,String s,String[] a) { return 0; }
}
