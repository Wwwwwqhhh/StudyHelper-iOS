import { CourseTimetable, CoursePeriodTime } from '../models/CourseImportModels';

export function courseTimeMinutes(value: string): number {

  if (!/^([01]\d|2[0-3]):[0-5]\d$/.test(value)) throw new Error('时间应使用 24 小时制 HH:mm，例如 08:05');
  return Number(value.slice(0, 2)) * 60 + Number(value.slice(3));
}

export function courseTimeText(minutes: number): string {
  if (!Number.isInteger(minutes) || minutes < 0 || minutes >= 1440) throw new Error('上课时间不能跨越当天 24 小时范围');
  return Math.floor(minutes / 60).toString().padStart(2, '0') + ':' + (minutes % 60).toString().padStart(2, '0');
}

export function createDefaultCourseTimetable(): CourseTimetable {
  const starts: string[] = ['08:05', '08:55', '10:00', '10:50', '11:40', '13:30', '14:20', '15:15'];
  let next: number = courseTimeMinutes(starts[starts.length - 1]) + 50;
  while (next + 45 < 1440) { starts.push(courseTimeText(next)); next += 50; }
  return { name: '默认', fixedDuration: true, duration: 45,
    periods: starts.map((start: string, index: number): CoursePeriodTime => {
      return { section: index + 1, startTime: start, endTime: courseTimeText(courseTimeMinutes(start) + 45) };
    }) };
}

export function validateCourseTimetable(value: CourseTimetable): void {
  if (value === null || typeof value !== 'object' || typeof value.name !== 'string' ||
    value.name.trim().length === 0 || value.name.length > 30 || typeof value.fixedDuration !== 'boolean' ||
    !Number.isInteger(value.duration) || value.duration < 1 || value.duration >= 1440 ||
    !Array.isArray(value.periods) || value.periods.length < 1 || value.periods.length > 30) {
    throw new Error('请填写时间表名称、有效时长及 1—30 节课的时间');
  }
  let previousEnd: number = -1;

  value.periods.forEach((period: CoursePeriodTime, index: number): void => {
    if (period === null || typeof period !== 'object' || period.section !== index + 1) throw new Error('节次应从第 1 节连续排列');
    let start: number;
    let end: number;
    try { start = courseTimeMinutes(period.startTime); end = courseTimeMinutes(period.endTime); }
    catch { throw new Error('第 ' + period.section.toString() + ' 节：请使用 00:00—23:59 的 HH:mm 时间'); }
    if (end <= start) throw new Error('第 ' + period.section.toString() + ' 节：下课时间应晚于上课时间');
    if (start < previousEnd) throw new Error('第 ' + period.section.toString() + ' 节与上一节时间重叠');
    if (value.fixedDuration && end - start !== value.duration) throw new Error('第 ' + period.section.toString() + ' 节不符合固定上课时长');
    previousEnd = end;
  });
}
