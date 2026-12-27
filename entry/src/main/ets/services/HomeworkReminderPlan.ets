import { DemoTask } from '../models/StudyModels';
import { homeworkDeadline, taskStatus } from './HomeworkPresentation';

export type HomeworkReminderUnit = 'day' | 'hour';

export interface HomeworkReminderRule {
  amount: number;
  unit: HomeworkReminderUnit;
}

export interface HomeworkReminderSettings {
  enabled: boolean;
  rules: HomeworkReminderRule[];
}

export interface HomeworkReminder {
  id: string;
  at: number;
  deadline: number;
  title: string;
  body: string;
}

export function reminderHours(rule: HomeworkReminderRule): number {
  return rule.amount * (rule.unit === 'day' ? 24 : 1);
}

export function reminderRuleText(rule: HomeworkReminderRule): string {
  return rule.amount.toString() + (rule.unit === 'day' ? ' 天' : ' 小时');
}

export function validReminderRule(rule: HomeworkReminderRule): boolean {
  return Number.isSafeInteger(rule.amount) && rule.amount > 0 &&
    (rule.unit === 'day' || rule.unit === 'hour') && Number.isSafeInteger(reminderHours(rule) * 3600000);
}

export function planHomeworkReminders(tasks: DemoTask[], settings: HomeworkReminderSettings,
  now: number, includeElapsed: boolean = false): HomeworkReminder[] {
  if (!settings.enabled) return [];
  const reminders: HomeworkReminder[] = [];
  const slots: Set<number> = new Set<number>();
  const rules: HomeworkReminderRule[] = settings.rules.filter((rule: HomeworkReminderRule): boolean => {
    const hours: number = reminderHours(rule);
    if (!validReminderRule(rule) || slots.has(hours)) return false;
    slots.add(hours);
    return true;
  });
  for (const task of tasks) {
    if (taskStatus(task) !== 'pending') continue;
    const deadline: number = homeworkDeadline(task, now);
    if (!Number.isFinite(deadline) || deadline <= now) continue;
    for (const rule of rules) {
      const hours: number = reminderHours(rule);
      const at: number = deadline - hours * 3600000;
      if (!includeElapsed && at <= now) continue;
      reminders.push({
        id: encodeURIComponent(task.id) + '/' + deadline.toString() + '/' + hours.toString(),
        at, deadline, title: '作业截止提醒',
        body: task.title + ' · ' + (task.course ? task.course + ' · ' : '') + '截止 ' + task.deadline
      });
    }
  }
  return reminders.sort((a: HomeworkReminder, b: HomeworkReminder): number =>
    a.at - b.at || a.id.localeCompare(b.id));
}
