package com.hdukk.studyhelper;

import android.Manifest;
import android.app.Activity;
import android.os.Build;
import android.content.pm.PackageManager;
import ohos.ace.adapter.capability.bridge.BridgePlugin;

public final class HomeworkReminderBridge extends BridgePlugin {
    static final int PERMISSION_REQUEST = 8262;
    private final Activity activity;
    private volatile boolean requesting;

    HomeworkReminderBridge(Activity activity) {
        super("StudyHelperHomeworkReminder", BridgeType.JSON_TYPE);
        this.activity = activity;
    }

    public String requestNotifications() {
        if (HomeworkReminderReceiver.notificationsAllowed(activity)) return "allowed";
        if (Build.VERSION.SDK_INT < 33 ||
                activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) {
            return "denied";
        }
        if (!requesting) {
            requesting = true;
            activity.runOnUiThread(() -> activity.requestPermissions(
                new String[]{ Manifest.permission.POST_NOTIFICATIONS }, PERMISSION_REQUEST));
        }
        return "pending";
    }

    public String notificationPermission() {
        if (requesting) return "pending";
        return HomeworkReminderReceiver.notificationsAllowed(activity) ? "allowed" : "denied";
    }

    void onPermissionResult() { requesting = false; }

    public String replaceReminders(String json) {
        try {
            HomeworkReminderReceiver.replace(activity.getApplicationContext(), json);
            return json.equals("[]") || HomeworkReminderReceiver.notificationsAllowed(activity) ? "" :
                "请在系统设置中允许应用通知。";
        } catch (Exception error) {
            return "更新系统提醒失败，请重新打开应用后重试。";
        }
    }
}
