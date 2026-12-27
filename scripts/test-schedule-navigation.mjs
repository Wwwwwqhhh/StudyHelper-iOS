import assert from 'node:assert/strict';
import test from 'node:test';
import { api } from './course-agent-test-api.mjs';

test('entering schedule computes the current Shanghai teaching week and weekday afresh', () => {
  const now = Date.parse('2026-10-28T08:00:00Z');
  assert.deepEqual(api.courseScheduleFocus('2026-09-14', now), { date: '2026-10-28', week: 7, day: 2 });
  assert.deepEqual(api.courseScheduleFocus('2026-09-09', now), { date: '2026-10-28', week: 8, day: 2 });
  assert.deepEqual(api.courseScheduleFocus('', now), { date: '2026-10-28', week: 1, day: 2 });
});

test('Shanghai midnight and Sunday to Monday advance the date, weekday and week together', () => {
  const before = api.courseScheduleFocus('2026-09-09', Date.parse('2026-09-13T15:59:59Z'));
  const after = api.courseScheduleFocus('2026-09-09', Date.parse('2026-09-13T16:00:00Z'));
  assert.deepEqual(before, { date: '2026-09-13', week: 1, day: 6 });
  assert.deepEqual(after, { date: '2026-09-14', week: 2, day: 0 });
});

test('before term and beyond week 60 retain the real current date instead of clamping to old dates', () => {
  for (const [start, now, week] of [
    ['2026-11-02', '2026-10-28T08:00:00Z', 0],
    ['2025-01-06', '2026-10-28T08:00:00Z', 95]
  ]) {
    const focus = api.courseScheduleFocus(start, Date.parse(now));
    assert.equal(focus.week, week);
    assert.equal(api.courseScheduleDisplayDate(start, focus.week, focus.day, focus.date), '2026-10-28');
    assert.equal(api.courseScheduleDisplayDate(start, focus.week, 0, focus.date), '2026-10-26');
    assert.equal(api.courseScheduleDisplayDate(start, focus.week, 6, focus.date), '2026-11-01');
  }
});

test('manual week browsing still uses the selected week rather than snapping to today', () => {
  assert.equal(api.courseScheduleDisplayDate('2026-09-14', 2, 6, '2026-10-28'), '2026-09-27');
  assert.equal(api.courseScheduleDisplayDate('2026-09-09', 1, 2, '2026-10-28'), '2026-09-09');
});

test('term progress ends on the last class date, including one-day terms', () => {
  const periods = [{ weekday: 1, weeks: [1] }, { weekday: 3, weeks: [1, 2] }, { weekday: 5, weeks: [2] }];
  const start = '2026-09-09';
  const last = api.courseScheduleLastClassDate(start, periods);
  assert.equal(last, '2026-09-18');
  assert.equal(api.courseScheduleEndDate(start, periods), '2026-09-20');
  assert.equal(api.courseScheduleLastClassDate(start, periods.slice(0, 1)), '');
  assert.equal(api.courseScheduleProgress(start, last, '2026-09-08'), 0);
  assert.equal(api.courseScheduleProgress(start, last, '2026-09-12'), 100 / 3);
  assert.equal(api.courseScheduleProgress(start, last, last), 100);
  assert.equal(api.courseScheduleProgress(start, last, '2026-09-19'), 100);
  assert.equal(api.courseScheduleProgress(start, start, start), 100);
});

test('week grid includes all days and all section rows while preserving overlapping courses', () => {
  const timetable = { name: '简短作息', fixedDuration: true, duration: 45,
    periods: [{ section: 1, startTime: '08:05', endTime: '08:50' }] };
  const entry = (id, weekday, startSection, endSection, weeks = [1]) => ({
    id, title: id, teacher: '教师', location: '教室', weekday, startSection, endSection, weeks,
    weeksText: '第1周', startTime: '', endTime: ''
  });
  const entries = [
    entry('开学前', 1, 1, 1), entry('网络', 3, 1, 2),
    entry('物理', 3, 2, 3), entry('英语', 3, 4, 4),
    entry('晚课', 7, 12, 13), entry('下周', 3, 1, 1, [2])
  ];
  const first = api.buildCourseWeekGrid(entries, '2026-09-09', 1, '2026-09-09', timetable);
  assert.equal(first.days.length, 7);
  assert.equal(first.days[0].date, '2026-09-07');
  assert.equal(first.days[0].count, 0);
  assert.deepEqual(first.days[2].blocks.map(block => [
    block.startSection, block.endSection, block.courses.map(course => course.id)
  ]), [[1, 3, ['网络', '物理']], [4, 4, ['英语']]]);
  assert.equal(first.days[6].blocks[0].courses[0].id, '晚课');
  assert.equal(first.periods.length, 13);
  assert.equal(first.periods[0].startTime, '08:05');
  assert.deepEqual(first.periods[12], { section: 13, startTime: '', endTime: '' });
  const second = api.buildCourseWeekGrid(entries, '2026-09-09', 2, '2026-09-09', timetable);
  assert.equal(second.days[2].blocks[0].courses[0].id, '下周');
  assert.equal(second.days[6].count, 0);
});

test('widget snapshots retain future weeks and show overlapping or late courses', () => {
  const timetable = { name: '课时', fixedDuration: true, duration: 45,
    periods: [{ section: 1, startTime: '08:05', endTime: '08:50' }] };
  const course = (title, startSection, endSection, weeks) => ({
    id: title, title, teacher: '任课教师', location: '教学楼 201', weekday: 1, startSection, endSection,
    startTime: '', endTime: '', weeksText: '', weeks
  });
  const snapshot = JSON.parse(JSON.stringify(api.makeScheduleWidgetSnapshot('2026-09-14', '秋季', [
    course('编译原理', 1, 2, [1, 2]), course('数据库', 2, 3, [1]), course('晚课', 13, 13, [2])
  ], timetable)));
  assert.equal(snapshot.version, 1);
  assert.deepEqual(snapshot.weeks.map(week => week.week), [1, 2]);
  assert.equal(api.scheduleWidgetView(snapshot, '2026-09-13').message, '尚未开学');
  const first = api.scheduleWidgetView(snapshot, '2026-09-20');
  const second = api.scheduleWidgetView(snapshot, '2026-09-21');
  assert.deepEqual([first.week, first.todayColumn, second.week, second.todayColumn], [1, 6, 2, 0]);
  assert.equal(second.days[0], '09/21');
  assert.equal(first.starts[0], '08:05');
  assert.equal(first.blocks[0].more, 1);
  assert.equal(first.ends[0], '08:50');
  assert.match(first.blocks[0].details, /编译原理[\s\S]*数据库[\s\S]*教学楼 201[\s\S]*任课教师/);
  assert.equal(second.rows, 13);
  assert.equal(second.blocks.length, 2);
  assert.equal(second.blocks[1].title, '晚课');
  assert.equal(second.blocks[0].fill, first.blocks[0].fill);
  assert.equal(api.scheduleWidgetView(snapshot, '2026-09-28').message, '本周暂无课程');
  const next = api.scheduleWidgetView(snapshot, '2026-09-20', true);
  assert.deepEqual(next.days, second.days);
  assert.deepEqual(next.blocks, second.blocks);
  assert.equal(next.todayColumn, -1);
  assert.equal(api.scheduleWidgetView(snapshot, '2026-09-13', true).week, 1);
  assert.equal(api.scheduleWidgetView(snapshot, '2026-09-21', true).message, '下周暂无课程');
});

for (const date of ['1900-01-01', '2000-02-29', '2024-02-29', '2026-10-28', '2100-12-31', '2200-12-31']) {
  test('picker calendar fields round trip without UTC or zero-based month shift: ' + date, () => {
    assert.equal(api.courseDateFromPicker(api.courseDatePickerValue(date)), date);
  });
}

test('wheel days follow leap years and month lengths across the full supported range', () => {
  assert.equal(api.coursePickerDayCount(1900, 2), 28);
  assert.equal(api.coursePickerDayCount(2000, 2), 29);
  assert.equal(api.coursePickerDayCount(2024, 2), 29);
  assert.equal(api.coursePickerDayCount(2026, 2), 28);
  assert.equal(api.coursePickerDayCount(2100, 2), 28);
  assert.equal(api.coursePickerDayCount(2200, 12), 31);
  assert.equal(api.coursePickerDayCount(2026, 4), 30);
  assert.throws(() => api.coursePickerDayCount(2201, 1));
  assert.throws(() => api.courseDatePickerValue('2026-02-29'));
});
