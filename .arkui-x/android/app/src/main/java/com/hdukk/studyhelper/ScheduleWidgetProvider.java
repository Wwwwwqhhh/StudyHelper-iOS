package com.hdukk.studyhelper;

import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.res.Configuration;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.view.View;
import android.widget.RemoteViews;
import android.util.Log;

import org.json.JSONException;
import org.json.JSONObject;

public final class ScheduleWidgetProvider extends AppWidgetProvider {
    static final String OPEN_SCHEDULE = "com.hdukk.studyhelper.action.OPEN_SCHEDULE_WIDGET";
    private static final String SHOW_WEEK = "com.hdukk.studyhelper.action.SHOW_WIDGET_WEEK";
    private static final String REFRESH_SCHEDULE = "com.hdukk.studyhelper.action.REFRESH_SCHEDULE_WIDGET";
    private static final String PREFS = "schedule_widget";
    private static final String SNAPSHOT = "v1";
    private static final Object SNAPSHOT_LOCK = new Object();

    static void publish(Context context, String json) throws JSONException {
        synchronized (SNAPSHOT_LOCK) {
            if (new JSONObject(json).optInt("version") != 1) throw new JSONException("Unsupported timetable");
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putString(SNAPSHOT, json).apply();
        }
        AppWidgetManager manager = AppWidgetManager.getInstance(context);
        int[] ids = manager.getAppWidgetIds(new ComponentName(context, ScheduleWidgetProvider.class));
        renderAll(context, manager, ids);
    }

    @Override public void onUpdate(Context context, AppWidgetManager manager, int[] ids) {
        renderAll(context, manager, ids);
    }

    static JSONObject readCurrentSchedule(Context context) {
        synchronized (SNAPSHOT_LOCK) {
            try {
                JSONObject snapshot = ScheduleWidgetDatabase.read(context);
                if (snapshot != null) {
                    context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                            .putString(SNAPSHOT, snapshot.toString()).apply();
                    return snapshot;
                }
            } catch (Exception error) {
                Log.w("ScheduleWidget", "Stored timetable refresh failed; keeping cache", error);
            }
            return readSnapshot(context);
        }
    }

    private static void renderAll(Context context, AppWidgetManager manager, int[] ids) {
        ScheduleWidgetProvider provider = new ScheduleWidgetProvider();
        for (int id : ids) provider.render(context, manager, id, manager.getAppWidgetOptions(id));
    }

    private static JSONObject readSnapshot(Context context) {
        String json = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(SNAPSHOT, "{}");
        try {
            return new JSONObject(json);
        } catch (JSONException error) {
            return new JSONObject();
        }
    }

    @Override public void onReceive(Context context, Intent intent) {
        boolean switchWeek = SHOW_WEEK.equals(intent.getAction());
        if (switchWeek || REFRESH_SCHEDULE.equals(intent.getAction())) {
            int id = intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID);
            if (id != AppWidgetManager.INVALID_APPWIDGET_ID) {
                if (switchWeek) {
                    context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                            .putBoolean("nextWeek:" + id, intent.getBooleanExtra("nextWeek", false)).apply();
                }
                AppWidgetManager manager = AppWidgetManager.getInstance(context);
                render(context, manager, id, manager.getAppWidgetOptions(id));
                if (!switchWeek) animateRefresh(context, manager, id);
            }
            return;
        }
        super.onReceive(context, intent);
    }

    private void animateRefresh(Context context, AppWidgetManager manager, int id) {
        String packageName = context.getPackageName();
        RemoteViews rotating = new RemoteViews(packageName, R.layout.schedule_widget);
        rotating.setViewVisibility(R.id.schedule_widget_refresh, View.INVISIBLE);
        rotating.setViewVisibility(R.id.schedule_widget_refresh_animation, View.VISIBLE);
        manager.partiallyUpdateAppWidget(id, rotating);

        PendingResult pending = goAsync();
        new Handler(Looper.getMainLooper()).postDelayed(() -> {
            try {
                RemoteViews stationary = new RemoteViews(packageName, R.layout.schedule_widget);
                stationary.setViewVisibility(R.id.schedule_widget_refresh_animation, View.INVISIBLE);
                stationary.setViewVisibility(R.id.schedule_widget_refresh, View.VISIBLE);
                manager.partiallyUpdateAppWidget(id, stationary);
            } finally {
                if (pending != null) pending.finish();
            }
        }, 750);
    }

    @Override public void onDeleted(Context context, int[] ids) {
        SharedPreferences.Editor editor = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit();
        for (int id : ids) editor.remove("nextWeek:" + id);
        editor.apply();
    }

    @Override public void onAppWidgetOptionsChanged(Context context, AppWidgetManager manager, int id, Bundle options) {
        render(context, manager, id, options);
    }

    private void render(Context context, AppWidgetManager manager, int id, Bundle options) {
        boolean landscape = context.getResources().getConfiguration().orientation == Configuration.ORIENTATION_LANDSCAPE;
        int width = options.getInt(landscape ? AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH :
                AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 280);
        boolean nextWeek = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getBoolean("nextWeek:" + id, false);
        RemoteViews view = new RemoteViews(context.getPackageName(), R.layout.schedule_widget);
        Intent open = new Intent(context, EntryEntryAbilityActivity.class)
                .setAction(OPEN_SCHEDULE)
                .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP | Intent.FLAG_ACTIVITY_SINGLE_TOP);
        view.setTextViewText(R.id.schedule_widget_heading, nextWeek ? "下周课表" : "本周课表");
        view.setTextViewText(R.id.schedule_widget_week_button, nextWeek ? "返回本周" : "查看下周");
        view.setOnClickPendingIntent(R.id.schedule_widget_heading,
                PendingIntent.getActivity(context, 0, open, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE));
        Intent switchWeek = new Intent(context, ScheduleWidgetProvider.class).setAction(SHOW_WEEK)
                .putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id).putExtra("nextWeek", !nextWeek);
        view.setOnClickPendingIntent(R.id.schedule_widget_week_button,
                PendingIntent.getBroadcast(context, id, switchWeek, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE));
        Intent refresh = new Intent(context, ScheduleWidgetProvider.class).setAction(REFRESH_SCHEDULE)
                .putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id);
        view.setOnClickPendingIntent(R.id.schedule_widget_refresh,
                PendingIntent.getBroadcast(context, id, refresh, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE));
        Intent rows = new Intent(context, ScheduleWidgetRows.class).putExtra("width", width).putExtra("nextWeek", nextWeek);
        rows.setData(Uri.parse("studyhelper-widget://rows/" + id + "/" + width + "/" + nextWeek));
        view.setRemoteAdapter(R.id.schedule_widget_rows, rows);
        int templateFlags = PendingIntent.FLAG_UPDATE_CURRENT;
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) templateFlags |= PendingIntent.FLAG_MUTABLE;
        view.setPendingIntentTemplate(R.id.schedule_widget_rows,
                PendingIntent.getActivity(context, 1, open, templateFlags));
        view.setEmptyView(R.id.schedule_widget_rows, R.id.schedule_widget_placeholder);
        manager.updateAppWidget(id, view);
        manager.notifyAppWidgetViewDataChanged(id, R.id.schedule_widget_rows);
    }
}
