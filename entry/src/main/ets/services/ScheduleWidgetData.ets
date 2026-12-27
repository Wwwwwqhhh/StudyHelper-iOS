import { CoursePeriodTime, CourseSchedule, CourseScheduleEntry, CourseTimetable } from '../models/CourseImportModels';
import { buildCourseWeekGrid, CourseGridBlock, CourseWeekGrid } from './CourseWeekGrid';
import { courseDateDay, courseDateText, courseTeachingWeek, courseToday, courseWeekday } from './CourseScheduleDate';

export interface ScheduleWidgetColor {
  fill: string;
  ink: string;
}

const COLORS: ScheduleWidgetColor[] = [
  { fill: '#DEEAD6', ink: '#294B34' }, { fill: '#D9ECE8', ink: '#20564C' },
  { fill: '#DCE9F3', ink: '#264F69' }, { fill: '#F4E8C9', ink: '#634A19' },
  { fill: '#F3E0D5', ink: '#714231' }, { fill: '#EDE3F1', ink: '#5A3B67' }
];

export interface ScheduleWidgetBlock {
  day: number;
  first: number;
  last: number;
  title: string;
  room: string;
  more: number;
  details?: string;
  fill: string;
  ink: string;
}

export interface ScheduleWidgetWeek {
  week: number;
  blocks: ScheduleWidgetBlock[];
}


export interface ScheduleWidgetSnapshot {
  version: number;
  startDate: string;
  term: string;
  periods: CoursePeriodTime[];
  weeks: ScheduleWidgetWeek[];
}

export interface ScheduleWidgetView {
  today: string;
  week: number;
  term: string;
  days: string[];
  todayColumn: number;
  rows: number;
  starts: string[];
  ends: string[];
  blocks: ScheduleWidgetBlock[];
  message: string;
}

export const WIDGET_MIN_ROWS: number = 8;

export function emptyScheduleWidgetSnapshot(): ScheduleWidgetSnapshot {
  return { version: 1, startDate: '', term: '', periods: [], weeks: [] };
}

export interface ScheduleWidgetSource {
  readSchedule(): Promise<CourseSchedule | undefined>;
  readCourseTimetable(): Promise<CourseTimetable>;
}


export async function readScheduleWidgetSnapshot(source: ScheduleWidgetSource): Promise<ScheduleWidgetSnapshot> {
  const schedule: CourseSchedule | undefined = await source.readSchedule();
  if (schedule === undefined) return emptyScheduleWidgetSnapshot();
  const timetable: CourseTimetable = await source.readCourseTimetable();
  return makeScheduleWidgetSnapshot(schedule.startDate, schedule.academicTerm, schedule.entries, timetable);
}

function widgetColor(title: string): ScheduleWidgetColor {
  let hash: number = 0;
  for (let index: number = 0; index < title.length; index++) {
    hash = (Math.imul(31, hash) + title.charCodeAt(index)) | 0;
  }
  return COLORS[(hash >>> 0) % COLORS.length];
}

export function makeScheduleWidgetSnapshot(startDate: string, term: string,
  entries: CourseScheduleEntry[], timetable: CourseTimetable): ScheduleWidgetSnapshot {
  if (!startDate) return emptyScheduleWidgetSnapshot();
  const scheduleWeeks: Set<number> = new Set();
  for (const entry of entries) {
    for (const week of entry.weeks) {
      if (Number.isInteger(week) && week >= 1 && week <= 60) scheduleWeeks.add(week);
    }
  }
  const weeks: ScheduleWidgetWeek[] = [];
  for (const week of Array.from(scheduleWeeks).sort((a: number, b: number): number => a - b)) {
    const grid: CourseWeekGrid = buildCourseWeekGrid(entries, startDate, week, startDate, timetable);
    const blocks: ScheduleWidgetBlock[] = [];
    for (let day: number = 0; day < grid.days.length; day++) {
      for (const block of grid.days[day].blocks) {
        const color: ScheduleWidgetColor = widgetColor(block.courses[0].title);
        const details: string = block.courses.map(course => [
          course.title,
          block.courses.length > 1 && course.sectionsText ? course.sectionsText : '',
          course.location === '教室未提供' ? '' : course.location,
          course.teacher ?? ''
        ].filter(value => value.length > 0).join('\n')).join('\n\n');
        blocks.push({
          day, first: block.startSection, last: block.endSection, title: block.courses[0].title,
          room: block.courses[0].location === '教室未提供' ? '' : block.courses[0].location,
          more: block.courses.length - 1, details, fill: color.fill, ink: color.ink
        });
      }
    }
    if (blocks.length > 0) weeks.push({ week, blocks });
  }
  return { version: 1, startDate, term, periods: timetable.periods, weeks };
}

export function scheduleWidgetView(snapshot: ScheduleWidgetSnapshot, today: string = courseToday(),
  nextWeek: boolean = false): ScheduleWidgetView {
  const weekday: number = courseWeekday(today) - 1;
  const monday: number = courseDateDay(today) - weekday + (nextWeek ? 7 : 0);
  const todayColumn: number = nextWeek ? -1 : weekday;
  const days: string[] = [];
  for (let day: number = 0; day < 7; day++) days.push(courseDateText(monday + day).slice(5).replace('-', '/'));
  const focusDate: string = nextWeek ? courseDateText(courseDateDay(today) + 7) : today;
  const week: number = snapshot.startDate ? courseTeachingWeek(snapshot.startDate, focusDate) : 0;
  const current: ScheduleWidgetWeek | undefined = snapshot.weeks.find((item: ScheduleWidgetWeek): boolean => item.week === week);
  const all: ScheduleWidgetBlock[] = current?.blocks ?? [];
  const rows: number = all.reduce((value: number, block: ScheduleWidgetBlock): number => Math.max(value, block.last), WIDGET_MIN_ROWS);
  const starts: string[] = [];
  const ends: string[] = [];
  for (let row: number = 0; row < rows; row++) {
    starts.push(snapshot.periods[row]?.startTime ?? '');
    ends.push(snapshot.periods[row]?.endTime ?? '');
  }
  return {
    today, week, term: snapshot.term, days, todayColumn, rows, starts, ends,
    blocks: all,
    message: !snapshot.startDate ? '打开课间学伴，导入你的课表' :
      week === 0 ? '尚未开学' : all.length === 0 ? (nextWeek ? '下周暂无课程' : '本周暂无课程') : ''
  };
}
