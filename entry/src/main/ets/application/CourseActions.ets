import { DemoCourse } from '../models/StudyModels';
import { StudyConversation } from '../models/StudyPersistenceModels';
import { StudyRepository } from '../services/StudyRepository';
import { CourseImportDraft, CourseSchedule, CourseScheduleEntry, CourseTimetable } from '../models/CourseImportModels';
import { CourseImportCommit } from '../models/CourseAgentModels';
import { courseScheduleFocus, courseScheduleDisplayDate, courseViewForDate } from '../services/CourseScheduleDate';
import { courseImportTasks } from '../services/CourseImportTaskService';



export interface CourseActionsHost {
  courseStartDate: string;
  todayDate: string;
  scheduleWeek: number;
  selectedDay: number;
  currentImportId: string;
  courseEntries: CourseScheduleEntry[];
  courseTerm: string;
  courseTimetable: CourseTimetable;
  canWrite(): boolean;
  courseTimeError: string;
  sheet: string;
  repository: StudyRepository | undefined;
  dataBusy: boolean;
  alive: boolean;
  showNotice(text: string): void;
  courseImportError: string;
  courseActionId: string;
  courseActionSession: string;
  courseLastIssue: string;
  expectedImportId: string;
  courseCommitId: string;
  courseImporting: boolean;
  sessionId: string;
  applyConversation(conversation: StudyConversation): void;
  selectedTab: number;
  storageError: string;
  deletionId: string;
  deletionKind: string;
  onScheduleChanged?(): void;
}

export class CourseActions {
  static focusScheduleToday(host: CourseActionsHost): void {
    const focus = courseScheduleFocus(host.courseStartDate);
    host.todayDate = focus.date;
    host.scheduleWeek = focus.week;
    host.selectedDay = focus.day;
  }

  static applySchedule(host: CourseActionsHost, schedule: CourseSchedule | undefined): void {
    host.currentImportId = schedule === undefined ? '' : schedule.importId;
    host.courseEntries = schedule === undefined ? [] : schedule.entries;
    host.courseStartDate = schedule === undefined ? '' : schedule.startDate;
    host.courseTerm = schedule === undefined ? '' : schedule.academicTerm;
    CourseActions.focusScheduleToday(host);
    host.onScheduleChanged?.();
  }

  static dailyCourses(host: CourseActionsHost, date: string): DemoCourse[] {
    return host.courseStartDate.length === 0 ? [] : courseViewForDate(host.courseEntries, host.courseStartDate, date, host.courseTimetable);
  }

  static openCourseTimes(host: CourseActionsHost): void {


    if (!host.canWrite()) return;
    host.courseTimeError = '';
    host.sheet = 'course-time';
  }

  static async saveCourseTimes(host: CourseActionsHost, value: CourseTimetable): Promise<void> {


    if (!host.canWrite() || host.repository === undefined) return;
    host.dataBusy = true;
    host.courseTimeError = '';
    try {
      const saved: CourseTimetable = await host.repository.saveCourseTimetable(value);


      if (host.alive) {
        host.courseTimetable = saved;
        host.onScheduleChanged?.();
        host.sheet = 'settings';
        host.showNotice('上课时间已保存');
      }
    } catch { if (host.alive) host.courseTimeError = '上课时间保存失败，原有设置保留，请重试。'; }
    finally { host.dataBusy = false; }
  }

  static selectedCourseDate(host: CourseActionsHost): string {
    return courseScheduleDisplayDate(host.courseStartDate, host.scheduleWeek, host.selectedDay, host.todayDate);
  }

  static openCourseImport(host: CourseActionsHost): void {



    if (!host.canWrite()) {
      return;
    }
    host.courseImportError = '';
    host.courseActionId = '';
    host.courseActionSession = '';
    host.courseLastIssue = '';
    host.expectedImportId = host.currentImportId;
    host.courseCommitId = 'import-' + Date.now().toString() + '-' + Math.floor(Math.random() * 1000000000).toString();

    host.courseImporting = true;
    courseImportTasks.start(host.courseCommitId, '', '');
  }

  static async handleCourseAction(host: CourseActionsHost, id: string, open: boolean): Promise<void> {


    if (!host.canWrite() || host.repository === undefined || host.courseImporting) return;
    host.dataBusy = true;
    try {
      const changed: boolean = await host.repository.updateCourseImportAction(id, open ? 'browsing' : 'cancelled',
        open ? '导入页已打开，等待你读取课表' : '已取消本次课表导入');


      if (!changed) { host.showNotice('这张卡片已失效，请重新发起导入'); return; }


      if (open) {
        host.courseActionId = id;
        host.courseLastIssue = '';
        host.courseActionSession = host.sessionId;
        host.expectedImportId = host.currentImportId;
        host.courseCommitId = 'import-' + Date.now().toString() + '-' + Math.floor(Math.random() * 1000000000).toString();
        host.courseImportError = '';
        host.courseImporting = true;
        courseImportTasks.start(host.courseCommitId, id, host.courseActionSession);
      }
      host.applyConversation(await host.repository.openSession(host.sessionId));
    } catch { host.showNotice('导入动作未能更新，请重试'); }
    finally { host.dataBusy = false; }
  }

  static async closeCourseImport(host: CourseActionsHost): Promise<void> {


    if (host.dataBusy) return;
    host.courseImporting = false;
    courseImportTasks.cancel(host.courseCommitId);


    if (host.selectedTab === 1) CourseActions.focusScheduleToday(host);


    if (host.courseActionId.length > 0 && host.repository !== undefined) {
      await host.repository.updateCourseImportAction(host.courseActionId,
        host.courseLastIssue.length > 0 ? 'failed' : 'cancelled',
        host.courseLastIssue.length > 0 ? '识别未完成，旧课表保留：' + host.courseLastIssue : '本次导入已取消，旧课表保留');


      if (host.sessionId === host.courseActionSession) host.applyConversation(await host.repository.openSession(host.sessionId));
    }
    host.courseActionId = '';
  }

  static reportCourseImportIssue(host: CourseActionsHost, text: string): void {
    host.courseLastIssue = text.slice(0, 400);


    if (host.courseActionId.length > 0 && host.repository !== undefined) {
      host.repository.recordCourseImportProgress(host.courseActionId,
        text.length > 0 ? '本次识别未通过，未保存：' + text : '课表候选已通过校验，等待你核对并确认保存')
        .catch(() => {});
    }
  }

  static async saveCourseImport(host: CourseActionsHost, draft: CourseImportDraft, startDate: string): Promise<void> {


    if (!host.canWrite() || host.repository === undefined) {
      return;
    }
    host.dataBusy = true;
    host.courseImportError = '';
    try {
      const commit: CourseImportCommit = { id: host.courseCommitId, expectedImportId: host.expectedImportId, actionId: host.courseActionId };
      courseImportTasks.requireConfirmation(commit.id, draft, startDate, host.courseActionId, host.courseActionSession);
      await host.repository.prepareCourseImportCommit(commit.id);
      const schedule: CourseSchedule = await host.repository.replaceSchedule(draft, startDate, commit);
      courseImportTasks.saved(commit.id, schedule.importId);


      if (host.alive) {
        CourseActions.applySchedule(host, schedule);
        host.currentImportId = schedule.importId;
        host.courseImporting = false;
        host.selectedTab = 1;
        host.showNotice('课表已保存到本机，开学日期保持为 ' + startDate);


        if (host.courseActionSession.length > 0 && host.sessionId === host.courseActionSession) {
          host.applyConversation(await host.repository.openSession(host.sessionId));
        }
        await host.repository.acknowledgeCourseImportCommit(commit.id);
      }
    } catch {
      try {
        const receipt: string = await host.repository.readCourseImportReceipt(host.courseCommitId);


        if (receipt.length > 0) {
          courseImportTasks.saved(host.courseCommitId, receipt);
          host.courseImporting = false;
          host.showNotice('本次课表已保存；显示刷新未完成，可在课表页核对。');
          try { CourseActions.applySchedule(host, await host.repository.readSchedule()); } catch { host.storageError = '课表已保存，本地显示读取失败，请重试读取。'; }


          if (host.courseActionSession.length > 0 && host.sessionId === host.courseActionSession) {
            try { host.applyConversation(await host.repository.openSession(host.sessionId)); } catch { host.storageError = '课表已保存，聊天回执刷新未完成，请重新打开会话。'; }
          }
        } else {
          host.courseImportError = '课表保存失败或确认对象已变化，旧课表保留；请返回重新核对后重试。';
        }
      } catch {
        host.courseImportError = '暂时无法确认保存结果，请重新读取本地记录；未自动重复提交。';
      }
    } finally {
      host.dataBusy = false;
    }
  }

  static requestClearSchedule(host: CourseActionsHost): void {


    if (!host.canWrite() || host.courseStartDate.length === 0) {
      return;
    }
    host.deletionId = '';
    host.deletionKind = 'schedule';
  }

  static async clearCourseSchedule(host: CourseActionsHost): Promise<void> {


    if (!host.canWrite() || host.repository === undefined || host.courseStartDate.length === 0) {
      return;
    }
    host.dataBusy = true;
    try {
      await host.repository.clearSchedule();


      if (host.alive) {
        CourseActions.applySchedule(host, undefined);
        host.showNotice('已清空本机课表，可重新从教务网站导入');
      }
    } catch {


      if (host.alive) {
        host.showNotice('课表清空失败，原课表保留，请重试');
      }
    } finally {
      host.dataBusy = false;
    }
  }
}
