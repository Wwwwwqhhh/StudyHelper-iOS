import { CourseScheduleEntry, CourseTimetable, CoursePeriodTime } from '../models/CourseImportModels';
import { DemoCourse } from '../models/StudyModels';

const DAY_MS: number = 86400000;

export function courseDateDay(value: string): number {

  if (!/^\d{4}-\d{2}-\d{2}$/.test(value)) {
    throw new Error('请输入 YYYY-MM-DD 格式的开学日期');
  }
  const parts: number[] = value.split('-').map((part: string): number => Number(part));
  if (parts[0] < 1900 || parts[0] > 2200) {
    throw new Error('日期年份应在 1900—2200 之间');
  }
  const date: Date = new Date(Date.UTC(parts[0], parts[1] - 1, parts[2]));
  if (date.getUTCFullYear() !== parts[0] || date.getUTCMonth() !== parts[1] - 1 ||
    date.getUTCDate() !== parts[2]) {
    throw new Error('日期不存在，请检查月份和天数');
  }
  return date.getTime() / DAY_MS;
}

export function courseDateText(day: number): string {
  const date: Date = new Date(day * DAY_MS);
  return date.getUTCFullYear().toString() + '-' + (date.getUTCMonth() + 1).toString().padStart(2, '0') +
    '-' + date.getUTCDate().toString().padStart(2, '0');
}

export function courseToday(now: number = Date.now()): string {

  return courseDateText(Math.floor((now + 8 * 3600000) / DAY_MS));
}

export function courseWeekday(value: string): number {
  const day: number = new Date(courseDateDay(value) * DAY_MS).getUTCDay();
  return day === 0 ? 7 : day;
}

export function courseTeachingWeek(start: string, date: string): number {

  const delta: number = courseDateDay(date) - courseDateDay(start);
  return delta < 0 ? 0 : Math.floor((delta + courseWeekday(start) - 1) / 7) + 1;
}

export interface CourseScheduleFocus {
  date: string;
  week: number;
  day: number;
}

export function courseScheduleFocus(start: string, now: number = Date.now()): CourseScheduleFocus {
  const date: string = courseToday(now);
  return { date: date, week: start.length === 0 ? 1 : courseTeachingWeek(start, date), day: courseWeekday(date) - 1 };
}

export function courseScheduleDisplayDate(start: string, week: number, day: number, today: string): string {
  if (start.length === 0 || week < 1 || week > 60) {
    return courseDateText(courseDateDay(today) - courseWeekday(today) + day + 1);
  }
  return courseDateForWeek(start, week, day + 1);
}


export function courseDatePickerValue(date: string): Date {
  courseDateDay(date);
  const parts: number[] = date.split('-').map((part: string): number => Number(part));
  return new Date(parts[0], parts[1] - 1, parts[2]);
}

export function courseDateFromPicker(value: Date): string {
  const date: string = value.getFullYear().toString() + '-' + (value.getMonth() + 1).toString().padStart(2, '0') +
    '-' + value.getDate().toString().padStart(2, '0');
  courseDateDay(date);
  return date;
}

export function coursePickerDayCount(year: number, month: number): number {
  if (!Number.isInteger(year) || year < 1900 || year > 2200 || !Number.isInteger(month) || month < 1 || month > 12) {
    throw new Error('Invalid picker year or month');
  }
  return new Date(Date.UTC(year, month, 0)).getUTCDate();
}

export function courseDateForWeek(start: string, week: number, weekday: number): string {
  return courseDateText(courseDateDay(start) - courseWeekday(start) + 1 + (week - 1) * 7 + weekday - 1);
}

export function courseScheduleLastClassDate(start: string, entries: CourseScheduleEntry[]): string {
  if (!start) return '';
  const firstDay: number = courseDateDay(start);
  let lastDay: number = firstDay - 1;
  for (const entry of entries) {
    if (!Number.isInteger(entry.weekday) || entry.weekday < 1 || entry.weekday > 7) continue;
    for (const week of entry.weeks) {
      if (Number.isInteger(week) && week >= 1 && week <= 60) {
        const day: number = courseDateDay(courseDateForWeek(start, week, entry.weekday));
        if (day >= firstDay) lastDay = Math.max(lastDay, day);
      }
    }
  }
  return lastDay >= firstDay ? courseDateText(lastDay) : '';
}

export function courseScheduleEndDate(start: string, entries: CourseScheduleEntry[]): string {
  const last: string = courseScheduleLastClassDate(start, entries);
  return last ? courseDateText(courseDateDay(last) + 7 - courseWeekday(last)) : '';
}

export function courseScheduleProgress(start: string, lastClass: string, today: string): number {
  if (!start || !lastClass) return 0;
  const first: number = courseDateDay(start);
  const last: number = courseDateDay(lastClass);
  const current: number = courseDateDay(today);
  if (current < first) return 0;
  if (current >= last) return 100;
  return Math.max(0, Math.min(100, (current - first) * 100 / (last - first)));
}

export function courseDateLabel(value: string): string {
  return value.slice(5).replace('-', '/') + ' · 周' + ['一', '二', '三', '四', '五', '六', '日'][courseWeekday(value) - 1];
}

export function courseViewForDate(entries: CourseScheduleEntry[], start: string, date: string,
  timetable?: CourseTimetable): DemoCourse[] {
  const week: number = courseTeachingWeek(start, date);
  if (week === 0) {
    return [];
  }
  return entries.filter((entry: CourseScheduleEntry): boolean =>
    entry.weekday === courseWeekday(date) && entry.weeks.includes(week))
    .sort((left: CourseScheduleEntry, right: CourseScheduleEntry): number => left.startSection - right.startSection)
    .map((entry: CourseScheduleEntry): DemoCourse => {
      const first: CoursePeriodTime | undefined = timetable?.periods.find((period: CoursePeriodTime): boolean => period.section === entry.startSection);
      const last: CoursePeriodTime | undefined = timetable?.periods.find((period: CoursePeriodTime): boolean => period.section === entry.endSection);
      return {
        id: entry.id,
        title: entry.title,
        location: entry.location || '教室未提供',
        start: first !== undefined && last !== undefined ? first.startTime : entry.startTime || '第' + entry.startSection.toString() + '节',
        end: first !== undefined && last !== undefined ? last.endTime : entry.endTime || (entry.endSection === entry.startSection ? '' : '至第' + entry.endSection.toString() + '节'),
        sectionsText: '第' + entry.startSection.toString() + (entry.startSection === entry.endSection ? '' : '—' + entry.endSection.toString()) + '节',
        day: entry.weekday - 1,
        category: '第' + week.toString() + '周',
        color: '#E9EDDF',
        teacher: entry.teacher,
        weeksText: entry.weeksText
      };
    });
}
