import { common } from '@kit.AbilityKit';
import { openStudyRepository } from './NativeStudyDatabase';
import { StudyRepository } from './StudyRepository';
import { DemoTask, DemoMessage } from '../models/StudyModels';
import { StudyConversation } from '../models/StudyPersistenceModels';
import { CourseImportDraft, CourseSchedule, CourseScheduleEntry, CourseTimetable } from '../models/CourseImportModels';
import { createDefaultCourseTimetable } from './CourseTimetableService';

// This fixture is copied ONLY into an isolated benchmark worktree. The production
// NativeStudyDatabase keeps its original signature and database name.
interface RepositoryBenchmarkMetric {
  name: string;
  operations: number;
  totalMs: number;
}

function check(condition: boolean): void {
  if (!condition) throw new Error('Anonymous repository benchmark assertion failed');
}

function draft(): CourseImportDraft {
  const entries: CourseScheduleEntry[] = [];
  for (let i: number = 0; i < 120; i++) {
    entries.push({ id: '', title: '匿名课程' + i.toString(), teacher: '测试教师', location: 'A101',
      weekday: i % 7 + 1, startSection: i % 12 + 1, endSection: i % 12 + 1,
      weeks: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16],
      weeksText: '1-16周', startTime: '', endTime: '' });
  }
  return { system: 'ai_generic', origin: 'https://fixture.invalid', academicTerm: '匿名测试学期',
    entries: entries, errors: [], warnings: [], duplicateCount: 0 };
}

async function measure(name: string, count: number, operation: (i: number) => Promise<void>): Promise<RepositoryBenchmarkMetric> {
  const start: number = Date.now();
  for (let i: number = 0; i < count; i++) await operation(i);
  return { name: name, operations: count, totalMs: Date.now() - start };
}

export async function runNativeRepositoryBenchmark(context: common.Context, version: string): Promise<void> {
  try {
    const run: string = Date.now().toString();
    for (let round: number = 0; round < 3; round++) {
      const databaseName: string = 'studyhelper-perf-' + version + '-' + run + '-' + round.toString() + '.db';
      const repository: StudyRepository = await openStudyRepository(context, databaseName);
      const tasks: DemoTask[] = [];
      for (let i: number = 0; i < 200; i++) tasks.push({ id: 'perf-' + i.toString(), title: '匿名作业' + i.toString(),
        course: '测试课程', deadline: '2026-12-01', done: false });
      const metrics: RepositoryBenchmarkMetric[] = [];
      metrics.push(await measure('initialize_200_tasks', 1, async () => { await repository.initialize(tasks); }));
      const courseDraft: CourseImportDraft = draft();
      const first: CourseSchedule = await repository.replaceSchedule(courseDraft, '2026-09-01');
      check(first.entries.length === 120);
      const welcome: DemoMessage[] = [{ id: 1, role: 'assistant', text: '匿名欢迎消息' }];
      const conversation: StudyConversation = await repository.createSession('demo', '', welcome);
      const sessionId: string = conversation.session.id;
      for (let i: number = 0; i < 20; i++) {
        await repository.appendUserMessage(sessionId, { id: i * 2 + 2, role: 'user', text: '匿名问题' });
        await repository.completeTurn(sessionId, i * 2 + 2,
          { id: i * 2 + 3, role: 'assistant', text: '\\[x^2+1\\]' }, true, 0, false);
      }
      metrics.push(await measure('read_120_courses', 30, async () => {
        const saved: CourseSchedule | undefined = await repository.readSchedule();
        check(saved !== undefined && saved.entries.length === 120);
      }));
      metrics.push(await measure('list_200_tasks', 30, async () => {
        check((await repository.listTasks()).length === 200);
      }));
      metrics.push(await measure('open_41_message_session', 20, async () => {
        const saved: StudyConversation = await repository.openSession(sessionId);
        check(saved.messages.length === 41 && saved.messages[40].text === '\\[x^2+1\\]');
      }));
      metrics.push(await measure('read_timetable', 30, async () => {
        check((await repository.readCourseTimetable()).periods.length === 17);
      }));
      const timetable: CourseTimetable = createDefaultCourseTimetable();
      metrics.push(await measure('save_timetable', 10, async () => { await repository.saveCourseTimetable(timetable); }));
      metrics.push(await measure('replace_120_courses', 10, async () => {
        await repository.replaceSchedule(courseDraft, '2026-09-01');
      }));
      metrics.push(await measure('append_complete_turn', 20, async (i: number) => {
        const id: number = i * 2 + 100;
        await repository.appendUserMessage(sessionId, { id: id, role: 'user', text: '匿名追加' });
        await repository.completeTurn(sessionId, id, { id: id + 1, role: 'assistant', text: '匿名回答' }, true, 0, false);
      }));
      metrics.push(await measure('mixed_queue_batch', 10, async () => {
        await Promise.all([repository.readSchedule(), repository.listTasks(), repository.readCourseTimetable(),
          repository.openSession(sessionId)]);
      }));
      const current: CourseSchedule | undefined = await repository.readSchedule();
      check(current !== undefined);
      let rejected: boolean = false;
      try {
        await repository.replaceSchedule(courseDraft, '2026-09-01',
          { id: 'wrong-confirmation', expectedImportId: 'wrong-id', actionId: '' });
      } catch { rejected = true; }
      check(rejected);
      const preserved: CourseSchedule | undefined = await repository.readSchedule();
      check(preserved !== undefined && current !== undefined && preserved.importId === current.importId);
      const commitId: string = 'test-confirmation';
      await repository.prepareCourseImportCommit(commitId);
      const committed: CourseSchedule = await repository.replaceSchedule(courseDraft, '2026-09-01',
        { id: commitId, expectedImportId: preserved === undefined ? '' : preserved.importId, actionId: '' });
      const repeated: CourseSchedule = await repository.replaceSchedule(courseDraft, '2026-09-01',
        { id: commitId, expectedImportId: '', actionId: '' });
      check(repeated.importId === committed.importId);
      check(await repository.readCourseImportReceipt(commitId) === committed.importId);
      const reopened: StudyRepository = await openStudyRepository(context, databaseName);
      await reopened.initialize([]);
      check((await reopened.listTasks()).length === 200);
      check((await reopened.openSession(sessionId)).session.messageCount === 81);
      check((await reopened.readSchedule())?.importId === committed.importId);
      console.info('SHDBBENCH_RESULT ' + JSON.stringify({ version: version, round: round, metrics: metrics, passed: true }));
    }
    console.info('SHDBBENCH_DONE ' + version);
  } catch (error) {
    console.error('SHDBBENCH_FAIL ' + version + ': ' + (error as Error).message);
  }
}
