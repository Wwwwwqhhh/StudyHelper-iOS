package com.hdukk.studyhelper;

import android.content.Intent;
import android.graphics.Bitmap;
import android.widget.RemoteViews;
import android.widget.RemoteViewsService;

public final class ScheduleWidgetRows extends RemoteViewsService {
    @Override public RemoteViewsFactory onGetViewFactory(Intent intent) {
        int width = intent.getIntExtra("width", 280);
        boolean nextWeek = intent.getBooleanExtra("nextWeek", false);
        return new RemoteViewsFactory() {
            private Bitmap timetable;
            private int sliceHeight;
            private String description;

            @Override public void onCreate() {}

            @Override public void onDataSetChanged() {
                ScheduleWidgetRenderer renderer = new ScheduleWidgetRenderer(width);
                timetable = renderer.draw(ScheduleWidgetProvider.readCurrentSchedule(ScheduleWidgetRows.this), nextWeek);
                sliceHeight = Math.round(timetable.getDensity() * 144 / 160f);
                description = renderer.description();
            }

            @Override public void onDestroy() { timetable = null; }

            @Override public int getCount() {
                return timetable == null ? 0 : (timetable.getHeight() + sliceHeight - 1) / sliceHeight;
            }

            @Override public RemoteViews getViewAt(int position) {
                if (position < 0 || position >= getCount()) return null;
                int top = position * sliceHeight;
                int height = Math.min(sliceHeight, timetable.getHeight() - top);
                Bitmap slice = Bitmap.createBitmap(timetable, 0, top, timetable.getWidth(), height);
                RemoteViews row = new RemoteViews(getPackageName(), R.layout.schedule_widget_row);
                row.setImageViewBitmap(R.id.schedule_widget_row_image, slice);
                row.setOnClickFillInIntent(R.id.schedule_widget_row_image, new Intent());
                if (position == 0) row.setContentDescription(R.id.schedule_widget_row_image, description);
                return row;
            }

            @Override public RemoteViews getLoadingView() { return null; }
            @Override public int getViewTypeCount() { return 1; }
            @Override public long getItemId(int position) { return position; }
            @Override public boolean hasStableIds() { return true; }
        };
    }
}
