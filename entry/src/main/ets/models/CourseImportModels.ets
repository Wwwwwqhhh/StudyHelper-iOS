
export interface CourseRawEntry {
  title: string;
  teacher: string;
  location: string;
  weekday: string;
  sections: string;
  weeks: string;
  startTime: string;
  endTime: string;
}

export interface CoursePeriodTime {
  section: number;
  startTime: string;
  endTime: string;
}

export interface CourseTimetable {

  name: string;
  fixedDuration: boolean;
  duration: number;
  periods: CoursePeriodTime[];
}

export interface CourseImportEnvelope {
  version: number;
  requestId: string;
  system: string;
  origin: string;
  ok: boolean;
  error: string;
  academicTerm: string;
  entries: CourseRawEntry[];
}

export interface CourseScheduleEntry {

  id: string;
  title: string;
  teacher: string;
  location: string;
  weekday: number;
  startSection: number;
  endSection: number;
  weeks: number[];
  weeksText: string;
  startTime: string;
  endTime: string;
}

export interface CourseSchedule {
  importId: string;
  system: string;
  origin: string;
  academicTerm: string;
  startDate: string;
  importedAt: number;
  entries: CourseScheduleEntry[];
}

export interface CourseImportDraft {
  system: string;
  origin: string;
  academicTerm: string;
  entries: CourseScheduleEntry[];
  errors: string[];
  warnings: string[];
  duplicateCount: number;
  evidenceText?: string;
}

export interface CourseSectionRange {
  start: number;
  end: number;
}
