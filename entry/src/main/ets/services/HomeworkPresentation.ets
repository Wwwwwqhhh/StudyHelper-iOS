
import { DemoTask } from '../models/StudyModels';

export function taskStatus(task: DemoTask): string {
  return task.status || (task.done ? 'completed' : 'pending');
}

// Site dates use China time. Missing years are resolved for display only against
// the last successful read (or today for manual items); the stored text is kept.
export function homeworkDeadline(task: DemoTask, now: number): number {
  const match: RegExpMatchArray | null = task.deadline.match(/(?:(\d{4})[-年/])?(\d{1,2})[-月/](\d{1,2})(?:日)?[^\d]*(?:周[一二三四五六日天]\s*)?(\d{1,2}):(\d{2})/);
  if (match === null) return Number.POSITIVE_INFINITY;
  const anchor: number = task.lastSyncedAt || now;
  const year: number = match[1] ? Number(match[1]) : new Date(anchor + 28800000).getUTCFullYear();
  let chosen: number = Number.POSITIVE_INFINITY;
  let distance: number = Number.POSITIVE_INFINITY;
  for (const candidate of match[1] ? [year] : [year-1,year,year+1]) {
    const timestamp: number = Date.UTC(candidate,Number(match[2])-1,Number(match[3]),Number(match[4])-8,Number(match[5]));
    const local: Date = new Date(timestamp+28800000);
    if (local.getUTCMonth() !== Number(match[2])-1 || local.getUTCDate() !== Number(match[3]) ||
      local.getUTCHours() !== Number(match[4]) || local.getUTCMinutes() !== Number(match[5])) continue;
    if (Math.abs(timestamp-anchor) < distance) { chosen=timestamp;distance=Math.abs(timestamp-anchor); }
  }
  return chosen;
}

export function homeworkUrgent(task: DemoTask, now: number): boolean {
  const deadline: number = homeworkDeadline(task,now);
  return taskStatus(task) === 'pending' && Number.isFinite(deadline) && deadline-now <= 43200000;
}



function compareHomeworkText(left: string, right: string): number {
  return left === right ? 0 : left < right ? -1 : 1;
}

export function sortedHomework(tasks: DemoTask[], now: number): DemoTask[] {
  const ranks: string[] = ['pending','awaiting_review','completed'];
  return tasks.slice().sort((a: DemoTask,b: DemoTask): number => {
    const state: number = ranks.indexOf(taskStatus(a))-ranks.indexOf(taskStatus(b));
    if (state !== 0) return state;
    const source: number = (a.source ? 1 : 0)-(b.source ? 1 : 0);
    if (source !== 0) return source;
    const ad: number = homeworkDeadline(a,now), bd: number = homeworkDeadline(b,now);
    if (ad !== bd) return ad < bd ? -1 : 1;
    const course: number = compareHomeworkText(a.course, b.course);
    return course || compareHomeworkText(a.id, b.id);
  });
}
