package com.hdukk.studyhelper;

import android.app.Activity;
import android.content.Intent;
import android.database.Cursor;
import android.net.Uri;
import android.os.Handler;
import android.os.Looper;
import android.provider.OpenableColumns;
import android.util.Base64;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.util.Locale;
import ohos.ace.adapter.capability.bridge.BridgePlugin;

public final class ChatAttachmentBridge extends BridgePlugin {

    static final int PICK_ATTACHMENT = 4520;
    private static final int MAX_BYTES = 8192;
    private static final int MAX_FILE_BYTES = 8 * 1024 * 1024;
    private final Activity activity;
    private final Handler main = new Handler(Looper.getMainLooper());
    private String pendingId;
    private boolean disposed;

    ChatAttachmentBridge(Activity activity) {
        super("StudyHelperChatAttachment", BridgeType.JSON_TYPE);
        this.activity = activity;
    }

    public String openChatAttachment(String id) {
        main.post(() -> {
            if (disposed) return;
            if (pendingId != null) {
                callMethod("chatAttachmentResult", id, "error", "", "已有文件选择正在进行");
                return;
            }
            pendingId = id;
            Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT);
            intent.addCategory(Intent.CATEGORY_OPENABLE);
            intent.setType("*/*");
            intent.putExtra(Intent.EXTRA_MIME_TYPES, new String[]{"text/*", "application/json",
                    "image/png", "image/jpeg", "image/webp", "image/gif", "image/bmp", "application/pdf",
                    "application/msword", "application/vnd.ms-powerpoint",
                    "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
                    "application/vnd.openxmlformats-officedocument.presentationml.presentation"});
            try {
                activity.startActivityForResult(intent, PICK_ATTACHMENT);
            } catch (RuntimeException ignored) {
                finish(id, "error", "", "无法打开系统文件选择器");
            }
        });
        return "accepted";
    }

    void onFileResult(int resultCode, Intent data) {
        String id = pendingId;
        if (id == null) return;
        if (resultCode != Activity.RESULT_OK) {
            finish(id, "cancelled", "", "");
            return;
        }
        Uri uri = data == null ? null : data.getData();
        if (uri == null) {
            finish(id, "error", "", "系统没有返回所选文件");
            return;
        }
        new Thread(() -> {

            try {
                String name = displayName(uri);
                boolean binary = name.toLowerCase(Locale.ROOT).matches(".*\\.(png|jpe?g|webp|gif|bmp|pdf|docx?|pptx?)");
                byte[] bytes = readFile(uri, binary ? MAX_FILE_BYTES : MAX_BYTES);
                String content = binary ? Base64.encodeToString(bytes, Base64.NO_WRAP) :
                        StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes)).toString();
                main.post(() -> finish(id, binary ? "binary" : "ok", name, content));
            } catch (AttachmentTooLarge error) {
                main.post(() -> finish(id, "error", "", error.getMessage()));
            } catch (Exception ignored) {
                main.post(() -> finish(id, "error", "", "无法读取所选文件"));
            }
        }, "StudyHelperChatAttachmentIO").start();
    }

    private String displayName(Uri uri) throws IOException {
        try (Cursor cursor = activity.getContentResolver().query(uri, new String[]{OpenableColumns.DISPLAY_NAME}, null, null, null)) {
            if (cursor != null && cursor.moveToFirst() && !cursor.isNull(0)) return cursor.getString(0);
        }
        throw new IOException("Document name could not be read");
    }

    private byte[] readFile(Uri uri, int limit) throws IOException {

        try (InputStream input = activity.getContentResolver().openInputStream(uri)) {
            if (input == null) throw new IOException("Document stream could not be opened");
            ByteArrayOutputStream buffer = new ByteArrayOutputStream();
            byte[] chunk = new byte[4096];
            int count;
            while ((count = input.read(chunk)) != -1) {
                if (buffer.size() + count > limit) throw new AttachmentTooLarge(limit);
                buffer.write(chunk, 0, count);
            }
            return buffer.toByteArray();
        }
    }

    private void finish(String id, String status, String name, String text) {
        if (!id.equals(pendingId)) return;
        pendingId = null;
        callMethod("chatAttachmentResult", id, status, name, text);
    }

    void dispose() {
        disposed = true;
        if (pendingId != null) finish(pendingId, "cancelled", "", "");
        release();
    }

    private static final class AttachmentTooLarge extends IOException {
        AttachmentTooLarge(int limit) {
            super(limit == MAX_FILE_BYTES ? "附件超过 8 MiB，请压缩后重试" : "附件超过 8 KB，请截取所需片段后重试");
        }
    }
}
