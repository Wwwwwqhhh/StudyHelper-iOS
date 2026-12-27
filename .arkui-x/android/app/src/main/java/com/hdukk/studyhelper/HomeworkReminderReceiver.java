package com.hdukk.studyhelper;

import android.app.AlarmManager;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.os.Build;
import java.util.HashSet;
import org.json.JSONArray;
import org.json.JSONObject;

public final class HomeworkReminderReceiver extends BroadcastReceiver {
    private static final String CHANNEL = "homework_deadlines";
    private static final String ALARM = "com.hdukk.studyhelper.HOMEWORK_REMINDER";
    private static final int FLAGS = PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE;

    static boolean notificationsAllowed(Context context) {
        NotificationManager manager = context.getSystemService(NotificationManager.class);
        NotificationChannel channel = manager.getNotificationChannel(CHANNEL);
        return manager.areNotificationsEnabled() &&
            (channel == null || channel.getImportance() != NotificationManager.IMPORTANCE_NONE);
    }

    private static SharedPreferences storage(Context context) {
        return context.getSharedPreferences(CHANNEL, Context.MODE_PRIVATE);
    }

    static synchronized void replace(Context context, String json) throws Exception {
        SharedPreferences store = storage(context);
        JSONArray previous = new JSONArray(store.getString("queue", "[]"));
        HashSet<String> alreadyScheduled = new HashSet<>();
        for (int index = 0; index < previous.length(); index++) {
            alreadyScheduled.add(previous.getJSONObject(index).getString("id"));
        }
        long now = System.currentTimeMillis();
        JSONArray desired = new JSONArray(json);
        JSONArray pending = new JSONArray();
        for (int index = 0; index < desired.length(); index++) {
            JSONObject event = desired.getJSONObject(index);
            if (event.getLong("at") > now || alreadyScheduled.contains(event.getString("id"))) pending.put(event);
        }
        persist(context, pending);
    }

    private static void persist(Context context, JSONArray pending) {
        if (!storage(context).edit().putString("queue", pending.toString()).commit()) {
            throw new IllegalStateException("Unable to persist reminder queue");
        }
        schedule(context, pending);
    }

    private static void schedule(Context context, JSONArray pending) {
        AlarmManager alarm = context.getSystemService(AlarmManager.class);
        PendingIntent operation = PendingIntent.getBroadcast(context, 0,
            new Intent(context, HomeworkReminderReceiver.class).setAction(ALARM), FLAGS);
        long next = Long.MAX_VALUE;
        long now = System.currentTimeMillis();
        for (int index = 0; index < pending.length(); index++) {
            JSONObject event = pending.optJSONObject(index);
            if (event != null && event.optLong("deadline") > now) next = Math.min(next, event.optLong("at"));
        }
        if (next == Long.MAX_VALUE) alarm.cancel(operation);
        else if (Build.VERSION.SDK_INT < 31 || alarm.canScheduleExactAlarms()) {
            alarm.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next, operation);
        } else {
            alarm.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next, operation);
        }
    }

    @Override
    public void onReceive(Context context, Intent intent) {
        if (!ALARM.equals(intent.getAction()) && !Intent.ACTION_BOOT_COMPLETED.equals(intent.getAction())) return;
        synchronized (HomeworkReminderReceiver.class) {
            try {
                JSONArray events = new JSONArray(storage(context).getString("queue", "[]"));
                JSONArray future = new JSONArray();
                JSONArray due = new JSONArray();
                long now = System.currentTimeMillis();
                for (int index = 0; index < events.length(); index++) {
                    JSONObject event = events.getJSONObject(index);
                    if (event.optLong("deadline") <= now) continue;
                    if (event.optLong("at") > now) future.put(event);
                    else due.put(event);
                }
                persist(context, future);
                if (!notificationsAllowed(context)) return;
                for (int index = 0; index < due.length(); index++) notify(context, due.getJSONObject(index));
            } catch (Exception error) {
                android.util.Log.w("HomeworkReminder", "Reminder delivery failed", error);
            }
        }
    }

    private static void notify(Context context, JSONObject event) {
        NotificationManager manager = context.getSystemService(NotificationManager.class);
        manager.createNotificationChannel(new NotificationChannel(CHANNEL, "作业截止提醒", NotificationManager.IMPORTANCE_DEFAULT));
        PendingIntent open = PendingIntent.getActivity(context, 0,
            new Intent(context, EntryEntryAbilityActivity.class).addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP | Intent.FLAG_ACTIVITY_SINGLE_TOP), FLAGS);
        Notification notification = new Notification.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_homework_notification)
            .setContentTitle(event.optString("title"))
            .setContentText(event.optString("body"))
            .setStyle(new Notification.BigTextStyle().bigText(event.optString("body")))
            .setContentIntent(open).setAutoCancel(true).build();
        manager.notify(event.optString("id"), 0, notification);
    }
}
