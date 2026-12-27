package com.hdukk.studyhelper;

import android.content.Context;
import android.database.Cursor;
import android.database.sqlite.SQLiteDatabase;
import org.json.JSONArray;
import org.json.JSONObject;
import java.io.File;

/** Read-only access to the existing ArkUI-X timetable; never creates or migrates a database. */
final class ScheduleWidgetDatabase {
    static JSONObject read(Context context) throws Exception {
        // ArkUI-X StageAssetProvider uses Android filesDir + /database.
        File file = find(new File(context.getFilesDir(), "database"), 3);
        if (file == null) return null;
        try (SQLiteDatabase db = SQLiteDatabase.openDatabase(file.getPath(), null, SQLiteDatabase.OPEN_READONLY)) {
            String start = "", term = "";
            JSONArray entries = new JSONArray(), periods = new JSONArray();
            // One SELECT reads metadata, entries and periods from one SQLite snapshot, without a write transaction.
            String sql = "SELECT 'meta' AS kind, start_date AS a, academic_term AS b, NULL AS c, NULL AS d, NULL AS e, NULL AS f, NULL AS g FROM current_schedule WHERE id = 1 "
                    + "UNION ALL SELECT 'entry', title, teacher, location, weekday, start_section, end_section, weeks FROM (SELECT * FROM schedule_entries ORDER BY weekday, start_section, id) "
                    + "UNION ALL SELECT 'period', section, start_time, end_time, NULL, NULL, NULL, NULL FROM (SELECT * FROM course_period_times ORDER BY section)";
            try (Cursor rows = db.rawQuery(sql, null)) {
                while (rows.moveToNext()) {
                    switch (rows.getString(0)) {
                        case "meta": start = rows.getString(1); term = rows.getString(2); break;
                        case "entry": entries.put(new JSONObject().put("title", rows.getString(1))
                                .put("teacher", rows.getString(2)).put("location", rows.getString(3)).put("weekday", rows.getInt(4))
                                .put("startSection", rows.getInt(5)).put("endSection", rows.getInt(6))
                                .put("weeks", new JSONArray(rows.getString(7)))); break;
                        case "period": periods.put(new JSONObject().put("section", rows.getInt(1))
                                .put("startTime", rows.getString(2)).put("endTime", rows.getString(3))); break;
                        default: throw new IllegalStateException("Unknown timetable row");
                    }
                }
            }
            return ScheduleWidgetSnapshot.project(start, term, entries, periods);
        }
    }

    private static File find(File directory, int depth) {
        File target = new File(directory, "studyhelper.db");
        if (target.isFile()) return target;
        if (depth == 0) return null;
        File[] files = directory.listFiles();
        if (files != null) for (File file : files) if (file.isDirectory()) {
            File found = find(file, depth - 1);
            if (found != null) return found;
        }
        return null;
    }
}
