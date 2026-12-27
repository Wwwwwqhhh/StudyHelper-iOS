package com.hdukk.studyhelper;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;
import java.util.TreeSet;

/** Projection for a widget created before ArkUI has published its first cache. */
final class ScheduleWidgetSnapshot {
    private static final String[] FILL = {"#DEEAD6", "#D9ECE8", "#DCE9F3", "#F4E8C9", "#F3E0D5", "#EDE3F1"};
    private static final String[] INK = {"#294B34", "#20564C", "#264F69", "#634A19", "#714231", "#5A3B67"};

    static JSONObject project(String start, String term, JSONArray entries, JSONArray periods) throws JSONException {
        JSONObject snapshot = new JSONObject().put("version", 1).put("startDate", start).put("term", term);
        JSONArray weeks = new JSONArray();
        snapshot.put("periods", start.isEmpty() ? new JSONArray() : periods).put("weeks", weeks);
        if (start.isEmpty()) return snapshot;
        LocalDate startDate = LocalDate.parse(start);
        TreeSet<Integer> numbers = new TreeSet<>();
        for (int i = 0; i < entries.length(); i++) {
            JSONArray values = entries.getJSONObject(i).getJSONArray("weeks");
            for (int j = 0; j < values.length(); j++) {
                int week = values.getInt(j);
                if (week >= 1 && week <= 60) numbers.add(week);
            }
        }
        for (int week : numbers) {
            JSONArray blocks = new JSONArray();
            for (int day = 1; day <= 7; day++) {
                if (week == 1 && day < startDate.getDayOfWeek().getValue()) continue;
                List<JSONObject> courses = new ArrayList<>();
                for (int i = 0; i < entries.length(); i++) {
                    JSONObject entry = entries.getJSONObject(i);
                    if (entry.getInt("weekday") == day && includes(entry.getJSONArray("weeks"), week)) courses.add(entry);
                }
                courses.sort(Comparator.comparingInt(entry -> entry.optInt("startSection")));
                List<JSONObject> group = new ArrayList<>();
                int last = 0;
                for (JSONObject course : courses) {
                    if (!group.isEmpty() && course.getInt("startSection") > last) {
                        blocks.put(block(day - 1, group, last));
                        group.clear();
                        last = 0;
                    }
                    group.add(course);
                    last = Math.max(last, course.getInt("endSection"));
                }
                if (!group.isEmpty()) blocks.put(block(day - 1, group, last));
            }
            if (blocks.length() > 0) weeks.put(new JSONObject().put("week", week).put("blocks", blocks));
        }
        return snapshot;
    }

    private static boolean includes(JSONArray values, int week) throws JSONException {
        for (int i = 0; i < values.length(); i++) if (values.getInt(i) == week) return true;
        return false;
    }

    private static JSONObject block(int day, List<JSONObject> group, int last) throws JSONException {
        JSONObject first = group.get(0);
        String title = first.getString("title");
        int color = (int) (Integer.toUnsignedLong(title.hashCode()) % FILL.length);
        List<String> details = new ArrayList<>();
        for (JSONObject course : group) {
            List<String> lines = new ArrayList<>();
            lines.add(course.getString("title"));
            int begin = course.getInt("startSection"), end = course.getInt("endSection");
            if (group.size() > 1) lines.add("第" + begin + (end == begin ? "" : "—" + end) + "节");
            String room = course.optString("location");
            if (!room.isEmpty() && !room.equals("教室未提供")) lines.add(room);
            if (!course.optString("teacher").isEmpty()) lines.add(course.getString("teacher"));
            details.add(String.join("\n", lines));
        }
        String room = first.optString("location");
        return new JSONObject().put("day", day).put("first", first.getInt("startSection")).put("last", last)
                .put("title", title).put("room", room.equals("教室未提供") ? "" : room).put("more", group.size() - 1)
                .put("details", String.join("\n\n", details)).put("fill", FILL[color]).put("ink", INK[color]);
    }
}
