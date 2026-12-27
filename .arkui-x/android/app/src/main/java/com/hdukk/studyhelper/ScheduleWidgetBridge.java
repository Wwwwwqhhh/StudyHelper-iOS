package com.hdukk.studyhelper;

import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.util.Log;

import ohos.ace.adapter.capability.bridge.BridgePlugin;

public final class ScheduleWidgetBridge extends BridgePlugin {
    private final Context context;
    private boolean pendingOpen;

    ScheduleWidgetBridge(Activity activity) {
        super("StudyHelperScheduleWidget", BridgeType.JSON_TYPE);
        context = activity.getApplicationContext();
        pendingOpen = isWidgetIntent(activity.getIntent());
    }

    public String publishScheduleWidget(String snapshot) {
        try {
            ScheduleWidgetProvider.publish(context, snapshot);
            return "ok";
        } catch (Exception error) {
            Log.w("ScheduleWidget", "Couldn't publish timetable", error);
            return "error";
        }
    }

    public synchronized boolean takeScheduleWidgetOpen() {
        boolean requested = pendingOpen;
        pendingOpen = false;
        return requested;
    }

    void onNewIntent(Intent intent) {
        if (!isWidgetIntent(intent)) return;
        synchronized (this) {
            pendingOpen = true;
        }
        callMethod("scheduleWidgetOpen");
    }

    private static boolean isWidgetIntent(Intent intent) {
        return intent != null && ScheduleWidgetProvider.OPEN_SCHEDULE.equals(intent.getAction());
    }
}
