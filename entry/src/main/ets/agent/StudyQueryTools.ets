
import { AIToolDefinition, AIJsonSchema } from '../models/AIChatModels';
import { DemoCourse, DemoTask } from '../models/StudyModels';
import { CourseSchedule, CourseTimetable } from '../models/CourseImportModels';
import { StudyRepository } from '../services/StudyRepository';
import { courseDateDay, courseDateText, courseTeachingWeek, courseViewForDate, courseWeekday } from '../services/CourseScheduleDate';
import { AgentToolExecutor } from './AgentModels';

interface StudyQueryArguments {
  fromDate?: string;
  toDate?: string;
  done?: string;
  course?: string;
}
interface StudyScheduleDay {
  date: string;
  weekday: string;
  teachingWeek: number;
  courses: DemoCourse[];
}
interface StudyScheduleQueryData {
  imported: boolean;
  fromDate: string;
  toDate: string;
  academicTerm?: string;
  days: StudyScheduleDay[];
  totalCount: number;
}
interface StudyHomeworkQueryData { tasks: DemoTask[]; totalCount: number; truncated: boolean; }

export function studyQueryDefinitions(): AIToolDefinition[] {
  const scheduleFields: Record<string, AIJsonSchema> = {};
  scheduleFields['fromDate'] = { type: 'string', description: '开始日期 YYYY-MM-DD' };
  scheduleFields['toDate'] = { type: 'string', description: '结束日期 YYYY-MM-DD' };
  const homeworkFields: Record<string, AIJsonSchema> = {};
  homeworkFields['done'] = { type: 'string', enum: ['all', 'pending', 'awaiting_review', 'completed'] };
  homeworkFields['course'] = { type: 'string', description: '课程名，空字符串表示不限课程' };
  const schedule: AIToolDefinition = { type: 'function', function: { name: 'query_schedule', description: '读取用户已导入的真实课表，日期含首尾，最多31天。将今天、明天等转换为给定当前日期对应的YYYY-MM-DD。未导入不代表无课。',
      parameters: { type: 'object', properties: scheduleFields, required: ['fromDate', 'toDate'], additionalProperties: false } } };
  const homework: AIToolDefinition = { type: 'function', function: { name: 'query_homework', description: '读取本机真实作业，可按三态和课程筛选，包含发布时间、截止时间原文及已完成得分。待批阅不属于未完成；缺失时间或年份不能补造。',
      parameters: { type: 'object', properties: homeworkFields, required: ['done', 'course'], additionalProperties: false } } };
  return [schedule, homework];
}

export class StudyQueryTools implements AgentToolExecutor {
  private source: () => StudyRepository | undefined;
  constructor(source: () => StudyRepository | undefined) { this.source = source; }

  private error(message: string): string {
    return JSON.stringify({ status: 'error', data: null, message: message, actionId: '' });
  }

  async execute(name: string, args: string, callId: string): Promise<string> {
    let value: StudyQueryArguments;
    try {
      value = JSON.parse(args) as StudyQueryArguments;
      if (value === null || typeof value !== 'object' || Array.isArray(value)) return this.error('查询参数必须是对象。');
      const keys: string[] = Object.keys(value);

      if (name === 'query_schedule') {
        if (keys.length !== 2 || !keys.includes('fromDate') || !keys.includes('toDate') ||
          typeof value.fromDate !== 'string' || typeof value.toDate !== 'string') return this.error('请提供起止日期。');
        const from: number = courseDateDay(value.fromDate);
        const to: number = courseDateDay(value.toDate);
        if (to < from || to - from >= 31) return this.error('查询日期必须按先后排列，且最多31天。');
      } else if (name === 'query_homework') {
        if (keys.length !== 2 || !keys.includes('done') || !keys.includes('course') ||
          typeof value.done !== 'string' || !['all', 'pending', 'awaiting_review', 'completed'].includes(value.done) ||
          typeof value.course !== 'string' || value.course.length > 60) return this.error('作业查询参数无效。');
      } else { return this.error('该查询工具未开放。'); }
    } catch { return this.error('查询参数或日期无效。'); }
    try {
      const repository: StudyRepository | undefined = this.source();
      if (repository === undefined) return this.error('本地学习数据尚未就绪，请稍后重试。');
      if (name === 'query_schedule') return await this.schedule(repository, value.fromDate as string, value.toDate as string);
      return await this.homework(repository, value.done as string, value.course as string);
    } catch { return this.error('读取本地学习数据失败，未得到查询结果，请稍后重试。'); }
  }

  private async schedule(repository: StudyRepository, fromDate: string, toDate: string): Promise<string> {
    const schedule: CourseSchedule | undefined = await repository.readSchedule();
    if (schedule === undefined) {

      const missing: StudyScheduleQueryData = { imported: false, fromDate: fromDate, toDate: toDate, days: [], totalCount: 0 };
      return JSON.stringify({ status: 'empty', data: missing, message: '尚未导入课表，无法判断这段时间的课程。', actionId: '' });
    }
    const timetable: CourseTimetable = await repository.readCourseTimetable();
    const days: StudyScheduleDay[] = [];
    let count: number = 0;
    const end: number = courseDateDay(toDate);
    for (let day: number = courseDateDay(fromDate); day <= end; day++) {
      const date: string = courseDateText(day);
      const courses: DemoCourse[] = courseViewForDate(schedule.entries, schedule.startDate, date, timetable);
      count += courses.length;
      days.push({ date: date, weekday: '周' + ['一', '二', '三', '四', '五', '六', '日'][courseWeekday(date) - 1],
        teachingWeek: courseTeachingWeek(schedule.startDate, date), courses: courses });
    }
    const data: StudyScheduleQueryData = { imported: true, fromDate: fromDate, toDate: toDate, academicTerm: schedule.academicTerm, days: days, totalCount: count };
    return JSON.stringify({ status: count > 0 ? 'ok' : 'empty', data: data,
      message: count > 0 ? '已读取保存的课表。' : '已导入课表，但所选日期没有排课。', actionId: '' });
  }

  private async homework(repository: StudyRepository, done: string, course: string): Promise<string> {
    const tasks: DemoTask[] = (await repository.listTasks()).filter((task: DemoTask): boolean =>
      (done === 'all' || (task.status || (task.done ? 'completed' : 'pending')) === done) && (course.trim().length === 0 || task.course === course.trim()));
    const data: StudyHomeworkQueryData = { tasks: tasks.slice(0, 50), totalCount: tasks.length, truncated: tasks.length > 50 };
    return JSON.stringify({ status: tasks.length > 0 ? 'ok' : 'empty', data: data,
      message: tasks.length > 0 ? '已读取保存的作业，截止时间保留原文。' : '没有符合条件的作业。', actionId: '' });
  }
}
