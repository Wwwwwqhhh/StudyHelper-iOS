package com.hdukk.studyhelper;

import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.Typeface;
import android.text.Layout;
import android.text.StaticLayout;
import android.text.TextPaint;

import org.json.JSONArray;
import org.json.JSONObject;

import java.time.DayOfWeek;
import java.time.LocalDate;
import java.time.ZoneId;
import java.time.temporal.ChronoUnit;
import java.time.temporal.TemporalAdjusters;

final class ScheduleWidgetRenderer {
    private static final int PAPER = 0xfff6f5ef;
    private static final int INK = 0xff263c35;
    private static final int FOREST = 0xff244b40;
    private static final int MUTED = 0xff65766a;
    private static final int LINE = 0xffe4e6da;
    private static final int TODAY = 0xffeaf0df;
    private static final String[] DAYS = {"一", "二", "三", "四", "五", "六", "日"};
    private final float width;
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final TextPaint blockPaint = new TextPaint(Paint.ANTI_ALIAS_FLAG);
    private String description = "本周课表";

    ScheduleWidgetRenderer(int width) {
        this.width = Math.max(160, Math.min(width, 620));
    }

    String description() {
        return description;
    }

    Bitmap draw(JSONObject snapshot, boolean nextWeek) {
        LocalDate today = LocalDate.now(ZoneId.of("Asia/Shanghai"));
        LocalDate focus = nextWeek ? today.plusWeeks(1) : today;
        LocalDate monday = focus.with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY));
        int todayColumn = nextWeek ? -1 : today.getDayOfWeek().getValue() - 1;
        String startText = snapshot.optString("startDate");
        LocalDate start = startText.isEmpty() ? null : LocalDate.parse(startText);
        int week = start == null || focus.isBefore(start) ? 0 : (int) ChronoUnit.WEEKS.between(
                start.with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY)), monday) + 1;
        JSONArray blocks = blocksFor(snapshot, week);
        int rows = 8;
        for (int i = 0; i < blocks.length(); i++) {
            JSONObject block = blocks.optJSONObject(i);
            if (block != null) rows = Math.max(rows, block.optInt("last"));
        }
        float height = blocks.length() == 0 ? 112 : 62 + rows * 44;
        float scale = Math.min(2, (float) Math.sqrt(650_000 / (width * height)));
        Bitmap bitmap = Bitmap.createBitmap((int) Math.ceil(width * scale),
                (int) Math.ceil(height * scale), Bitmap.Config.ARGB_8888);
        bitmap.setDensity(Math.round(160 * scale));
        Canvas canvas = new Canvas(bitmap);
        canvas.scale(scale, scale);
        canvas.drawColor(PAPER);
        description = nextWeek ? "下周课表" : "本周课表";
        if (week > 0) text(canvas, "第 " + week + " 周", 10, 15, 11, FOREST, true, Paint.Align.LEFT);
        if (blocks.length() == 0) {
            String message = start == null ? "打开课间学伴，导入你的课表" : week == 0 ? "尚未开学" :
                    nextWeek ? "下周暂无课程" : "本周暂无课程";
            text(canvas, message, width / 2, height / 2, 12, MUTED, false, Paint.Align.CENTER);
            description += "，" + message;
            return bitmap;
        }

        float left = 35;
        float column = (width - left - 8) / 7;
        float top = 54;
        float bottom = height - 10;
        float row = (bottom - top) / rows;
        for (int day = 0; day < 7; day++) {
            float x = left + day * column;
            LocalDate date = monday.plusDays(day);
            if (day == todayColumn) round(canvas, x, 31, x + column, bottom, 5, TODAY);
            text(canvas, DAYS[day], x + column / 2, 41, 10, INK, day == todayColumn, Paint.Align.CENTER);
            text(canvas, date.getMonthValue() + "/" + date.getDayOfMonth(), x + column / 2, 51, 8,
                    day == todayColumn ? FOREST : MUTED, false, Paint.Align.CENTER);
            rule(canvas, x, top, x, bottom);
        }
        JSONArray periods = snapshot.optJSONArray("periods");
        for (int period = 0; period < rows; period++) {
            float y = top + period * row;
            rule(canvas, left, y, width - 8, y);
            JSONObject time = periods == null ? null : periods.optJSONObject(period);
            String label = Integer.toString(period + 1);
            if (time != null) label += "\n" + time.optString("startTime") + "\n" + time.optString("endTime");
            fitText(canvas, label, 5, y + 1, left - 6, row - 2, 9, INK, Layout.Alignment.ALIGN_CENTER);
        }

        int todayCount = 0;
        for (int i = 0; i < blocks.length(); i++) {
            JSONObject block = blocks.optJSONObject(i);
            if (block == null) continue;
            int day = block.optInt("day", -1);
            int first = block.optInt("first");
            int last = block.optInt("last");
            if (day == todayColumn) todayCount += 1 + block.optInt("more");
            if (day < 0 || day >= 7 || first < 1 || first > last) continue;
            float x = left + column * day + 1;
            float y = top + row * (first - 1) + 1;
            float end = top + row * last - 1;
            int ink = Color.parseColor(block.optString("ink", "#244B40"));
            round(canvas, x, y, x + column - 2, end, 5, Color.parseColor(block.optString("fill", "#DEEAD6")));
            String details = block.optString("details");
            if (details.isEmpty()) {
                details = block.optString("title") + "\n" + block.optString("room");
            }
            fitText(canvas, details.trim(), x + 2, y + 1, column - 6, end - y - 2,
                    column >= 34 ? 12 : 10, ink, Layout.Alignment.ALIGN_NORMAL);
        }
        description += "，第 " + week + " 周" + (nextWeek ? "" : "，今天 " + todayCount + " 门课");
        return bitmap;
    }

    private JSONArray blocksFor(JSONObject snapshot, int week) {
        JSONArray weeks = snapshot.optJSONArray("weeks");
        if (week > 0 && week <= 60 && weeks != null) {
            for (int i = 0; i < weeks.length(); i++) {
                JSONObject data = weeks.optJSONObject(i);
                if (data != null && data.optInt("week") == week && data.optJSONArray("blocks") != null) {
                    return data.optJSONArray("blocks");
                }
            }
        }
        return new JSONArray();
    }

    private void round(Canvas canvas, float l, float t, float r, float b, float radius, int color) {
        paint.setColor(color);
        canvas.drawRoundRect(l, t, r, b, radius, radius, paint);
    }

    private void rule(Canvas canvas, float x, float y, float endX, float endY) {
        paint.setColor(LINE);
        paint.setStrokeWidth(.5f);
        canvas.drawLine(x, y, endX, endY, paint);
    }

    private void text(Canvas canvas, String value, float x, float y, float size, int color, boolean bold, Paint.Align align) {
        paint.setColor(color);
        paint.setTextSize(size);
        paint.setTextAlign(align);
        paint.setTypeface(bold ? Typeface.DEFAULT_BOLD : Typeface.DEFAULT);
        canvas.drawText(value, x, y, paint);
    }

    private void fitText(Canvas canvas, String value, float x, float y, float width, float height,
                         float size, int color, Layout.Alignment alignment) {
        if (height <= 0 || width < 1) return;
        blockPaint.setColor(color);
        StaticLayout layout;
        do {
            blockPaint.setTextSize(size);
            layout = StaticLayout.Builder.obtain(value, 0, value.length(), blockPaint, (int) width)
                    .setAlignment(alignment).setIncludePad(false).build();
            size -= 0.5f;
        } while (layout.getHeight() > height && size >= 6);
        canvas.save();
        canvas.clipRect(x, y, x + width, y + height);
        canvas.translate(x, y + Math.max(0, (height - layout.getHeight()) / 2));
        layout.draw(canvas);
        canvas.restore();
    }
}
