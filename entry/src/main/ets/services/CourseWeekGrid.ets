import { CoursePeriodTime, CourseScheduleEntry, CourseTimetable } from '../models/CourseImportModels';
import { DemoCourse } from '../models/StudyModels';
import { courseScheduleDisplayDate, courseViewForDate } from './CourseScheduleDate';

export interface CourseGridBlock {
  startSection: number;
  endSection: number;
  courses: DemoCourse[];
}

export interface CourseGridDay {
  date: string;
  count: number;
  blocks: CourseGridBlock[];
}

export interface CourseWeekGrid {
  days: CourseGridDay[];
  periods: CoursePeriodTime[];
}

export function buildCourseWeekGrid(entries: CourseScheduleEntry[], start: string, week: number,
  today: string, timetable: CourseTimetable): CourseWeekGrid {
  const validWeek: boolean = start.length > 0 && week >= 1 && week <= 60;
  const byId: Map<string, CourseScheduleEntry> = new Map();
  for (const entry of entries) byId.set(entry.id, entry);

  const days: CourseGridDay[] = [];
  let lastSection: number = timetable.periods.length;
  for (let day: number = 0; day < 7; day++) {
    const date: string = courseScheduleDisplayDate(start, week, day, today);
    const courses: DemoCourse[] = validWeek ? courseViewForDate(entries, start, date, timetable) : [];
    const blocks: CourseGridBlock[] = [];
    for (const course of courses) {
      const entry: CourseScheduleEntry | undefined = byId.get(course.id);
      if (entry === undefined) continue;
      lastSection = Math.max(lastSection, entry.endSection);
      const last: CourseGridBlock | undefined = blocks[blocks.length - 1];
      if (last !== undefined && entry.startSection <= last.endSection) {

        last.endSection = Math.max(last.endSection, entry.endSection);
        last.courses.push(course);
      } else {
        blocks.push({ startSection: entry.startSection, endSection: entry.endSection, courses: [course] });
      }
    }
    days.push({ date, count: courses.length, blocks });
  }
  const periods: CoursePeriodTime[] = timetable.periods.slice();
  for (let section: number = periods.length + 1; section <= lastSection; section++) {
    periods.push({ section, startTime: '', endTime: '' });
  }
  return { days, periods };
}
