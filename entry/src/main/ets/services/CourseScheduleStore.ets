import { StudyDatabase, StudyRow } from '../models/StudyPersistenceModels';
import { CourseImportDraft, CourseSchedule, CourseScheduleEntry, CourseTimetable, CoursePeriodTime } from '../models/CourseImportModels';
import { validateCourseTimetable } from './CourseTimetableService';
import { courseDateDay } from './CourseScheduleDate';
import { CourseImportCommit } from '../models/CourseAgentModels';
import { StudyDatabaseAccess } from './StudyDatabaseAccess';
import { ScheduleWidgetSource } from './ScheduleWidgetData';


export class CourseScheduleStore implements ScheduleWidgetSource {
  private database: StudyDatabase;
  private access: StudyDatabaseAccess;

  constructor(database: StudyDatabase, access: StudyDatabaseAccess) {
    this.database = database;
    this.access = access;
  }

  readSchedule(): Promise<CourseSchedule | undefined> {
    return this.access.serialized(() => this.readScheduleData());
  }

  readCourseTimetable(): Promise<CourseTimetable> {
    return this.access.serialized(async () => {
      const rows: StudyRow[] = await this.database.query('SELECT * FROM course_timetable WHERE id = 1', []);


      if (rows.length !== 1) throw new Error('上课时间表读取失败');
      const periods: StudyRow[] = await this.database.query('SELECT * FROM course_period_times ORDER BY section', []);
      const value: CourseTimetable = { name: rows[0]['name'] as string,
        fixedDuration: rows[0]['fixed_duration'] === 1, duration: rows[0]['duration'] as number,
        periods: periods.map((row: StudyRow): CoursePeriodTime => {
          return { section: row['section'] as number, startTime: row['start_time'] as string, endTime: row['end_time'] as string };
        }) };
      validateCourseTimetable(value);
      return value;
    });
  }

  saveCourseTimetable(value: CourseTimetable): Promise<CourseTimetable> {

    const snapshot: CourseTimetable = JSON.parse(JSON.stringify(value)) as CourseTimetable;
    return this.access.serialized(async () => {
      validateCourseTimetable(snapshot);
      snapshot.name = snapshot.name.trim();
      return this.access.transaction(async () => {
        await this.writeTimetableData(snapshot);
        return snapshot;
      });
    });
  }


  async writeTimetableData(value: CourseTimetable): Promise<void> {
    await this.database.execute('INSERT OR REPLACE INTO course_timetable VALUES (1, ?, ?, ?)',
      [value.name.trim(), value.fixedDuration ? 1 : 0, value.duration]);
    await this.database.execute('DELETE FROM course_period_times', []);
    for (const period of value.periods) {
      await this.database.execute('INSERT INTO course_period_times VALUES (?, ?, ?)',
        [period.section, period.startTime, period.endTime]);
    }
  }

  private async readScheduleData(): Promise<CourseSchedule | undefined> {
      const metadata: StudyRow[] = await this.database.query('SELECT * FROM current_schedule WHERE id = 1', []);


      if (metadata.length === 0) {
        return undefined;
      }
      const rows: StudyRow[] = await this.database.query('SELECT * FROM schedule_entries ORDER BY weekday, start_section, id', []);
      const entries: CourseScheduleEntry[] = rows.map((row: StudyRow): CourseScheduleEntry => {
        return {
          id: row['id'] as string, title: row['title'] as string, teacher: row['teacher'] as string,
          location: row['location'] as string, weekday: row['weekday'] as number,
          startSection: row['start_section'] as number, endSection: row['end_section'] as number,
          weeks: JSON.parse(row['weeks'] as string) as number[], weeksText: row['weeks_text'] as string,
          startTime: row['start_time'] as string, endTime: row['end_time'] as string
        };
      });
      const row: StudyRow = metadata[0];
      const schedule: CourseSchedule = {
        importId: row['import_id'] as string, system: row['system'] as string, origin: row['origin'] as string,
        academicTerm: row['academic_term'] as string, startDate: row['start_date'] as string,
        importedAt: row['imported_at'] as number, entries: entries
      };
      return schedule;
  }

  replaceSchedule(draft: CourseImportDraft, startDate: string,
    commit?: CourseImportCommit): Promise<CourseSchedule> {
    return this.access.serialized(async () => {
      courseDateDay(startDate);


      if (draft.errors.length > 0 || draft.entries.length === 0 || draft.entries.length > 2000 ||
        !['zhengfang_new', 'qiangzhi', 'ai_generic'].includes(draft.system) ||
        !/^https?:\/\/[^/?#@]+$/.test(draft.origin) || draft.academicTerm.length > 200) {
        throw new Error('Invalid course import');
      }
      for (const entry of draft.entries) {


        if (entry.title.trim().length === 0 || entry.title.length > 200 ||
          entry.teacher.length > 200 || entry.location.length > 300 || entry.weeksText.length > 500 ||
          !Number.isInteger(entry.weekday) || entry.weekday < 1 || entry.weekday > 7 ||
          !Number.isInteger(entry.startSection) || !Number.isInteger(entry.endSection) ||
          entry.startSection < 1 || entry.endSection > 30 || entry.startSection > entry.endSection ||
          entry.weeks.length === 0 || entry.weeks.length > 60 ||
          entry.weeks.some((week: number): boolean => !Number.isInteger(week) || week < 1 || week > 60)) {
          throw new Error('Invalid course entry');
        }
      }

      const snapshot: CourseImportDraft = JSON.parse(JSON.stringify(draft)) as CourseImportDraft;
      const now: number = Date.now();
      const batch: string = 'courses-' + now.toString() + '-' + Math.floor(Math.random() * 1000000000).toString();
      const entries: CourseScheduleEntry[] = snapshot.entries.map((entry: CourseScheduleEntry, index: number): CourseScheduleEntry => {
        entry.id = batch + '-' + index.toString();
        return entry;
      });
      const schedule: CourseSchedule = {
        importId: batch, system: snapshot.system, origin: snapshot.origin, academicTerm: snapshot.academicTerm,
        startDate: startDate, importedAt: now, entries: entries
      };
      const digest: string = JSON.stringify([snapshot.system, snapshot.origin, snapshot.academicTerm, startDate,
        snapshot.entries.map((entry: CourseScheduleEntry) => {
          return [entry.title, entry.teacher, entry.location, entry.weekday, entry.startSection, entry.endSection,
            entry.weeks, entry.weeksText, entry.startTime, entry.endTime];
        })]);
      return this.access.transaction(async () => {


        if (commit !== undefined) {

          const receipts: StudyRow[] = await this.database.query('SELECT * FROM course_import_receipts WHERE id = ?', [commit.id]);


          if (receipts.length > 0) {


            if (receipts[0]['digest'] !== digest) throw new Error('Confirmation changed');
            const current: CourseSchedule | undefined = await this.readScheduleData();


            if (current !== undefined && current.importId === receipts[0]['import_id']) return current;
            throw new Error('This import was already committed and is no longer current');
          }


          if (commit.id.length === 0 || commit.id.length > 300) throw new Error('Invalid confirmation');
          const current: StudyRow[] = await this.database.query('SELECT import_id FROM current_schedule WHERE id = 1', []);


          if ((current.length > 0 ? current[0]['import_id'] : '') !== commit.expectedImportId) {
            throw new Error('Current schedule changed; confirm again');
          }


          if (commit.actionId.length > 0) {
            const actions: StudyRow[] = await this.database.query('SELECT state FROM course_import_actions WHERE id = ?', [commit.actionId]);


            if (actions.length !== 1 || actions[0]['state'] !== 'browsing') throw new Error('Import action is no longer active');
          }
        }
        await this.database.execute('DELETE FROM schedule_entries', []);
        await this.database.execute('DELETE FROM current_schedule', []);
        await this.database.execute('INSERT INTO current_schedule VALUES (1, ?, ?, ?, ?, ?, ?)',
          [batch, schedule.system, schedule.origin, schedule.academicTerm, startDate, now]);
        for (const entry of entries) {
          await this.database.execute('INSERT INTO schedule_entries VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
            [entry.id, entry.title, entry.teacher, entry.location, entry.weekday, entry.startSection,
              entry.endSection, JSON.stringify(entry.weeks), entry.weeksText, entry.startTime, entry.endTime]);
        }


        if (commit !== undefined) {
          await this.database.execute('INSERT INTO course_import_receipts VALUES (?, ?, ?, ?, ?)',
            [commit.id, batch, digest, entries.length, now]);


          if (commit.actionId.length > 0) {
            await this.database.execute("UPDATE course_import_actions SET state = 'saved', result = ? WHERE id = ? AND state = 'browsing'",
              ['课表已保存到本机 · ' + entries.length.toString() + ' 条安排', commit.actionId]);
          }
        }
        return schedule;
      });
    });
  }

  clearSchedule(): Promise<void> {
    return this.access.serialized(() => this.access.transaction(async () => {
      await this.database.execute('DELETE FROM schedule_entries', []);
      await this.database.execute('DELETE FROM current_schedule', []);
    }));
  }

  readCourseImportReceipt(id: string): Promise<string> {
    return this.access.serialized(async () => {
      const rows: StudyRow[] = await this.database.query('SELECT import_id FROM course_import_receipts WHERE id = ?', [id]);
      return rows.length === 0 ? '' : rows[0]['import_id'] as string;
    });
  }

  prepareCourseImportCommit(id: string): Promise<void> {
    return this.access.serialized(() => this.database.execute("INSERT OR REPLACE INTO app_state VALUES ('pending_course_import', ?)", [id]));
  }

  readPendingCourseImportCommit(): Promise<string> {
    return this.access.serialized(async () => {
      const rows: StudyRow[] = await this.database.query("SELECT value FROM app_state WHERE key = 'pending_course_import'", []);
      return rows.length === 0 ? '' : rows[0]['value'] as string;
    });
  }

  acknowledgeCourseImportCommit(id: string): Promise<void> {
    return this.access.serialized(() => this.database.execute("DELETE FROM app_state WHERE key = 'pending_course_import' AND value = ?", [id]));
  }

  updateCourseImportAction(id: string, state: string, result: string): Promise<boolean> {
    return this.access.serialized(() => this.access.transaction(async () => {


      if (!['browsing', 'cancelled', 'failed'].includes(state)) throw new Error('Invalid import action state');
      const rows: StudyRow[] = await this.database.query('SELECT state FROM course_import_actions WHERE id = ?', [id]);


      if (rows.length !== 1 || !['pending', 'browsing'].includes(rows[0]['state'] as string) ||
        (state === 'browsing' && rows[0]['state'] !== 'pending')) return false;
      await this.database.execute('UPDATE course_import_actions SET state = ?, result = ? WHERE id = ?', [state, result.slice(0, 500), id]);
      return true;
    }));
  }

  recordCourseImportProgress(id: string, result: string): Promise<void> {
    return this.access.serialized(() => this.database.execute(
      "UPDATE course_import_actions SET result = ? WHERE id = ? AND state = 'browsing'", [result.slice(0, 500), id]));
  }
}
