import { common } from '@kit.AbilityKit';
import preferences from '@ohos.data.preferences';
import { currentPlatform } from './CurrentPlatform';
import { DemoTask } from '../models/StudyModels';
import { HomeworkReminderSettings, HomeworkReminderRule, planHomeworkReminders, reminderHours,
  validReminderRule } from './HomeworkReminderPlan';

let publication: Promise<string> = Promise.resolve('');
let revision: number = 0;

export async function loadHomeworkReminderSettings(context: common.Context): Promise<HomeworkReminderSettings> {
  const store = await preferences.getPreferences(context, 'homework-reminders');
  const data = JSON.parse((await store.get('settings', '{"enabled":false,"rules":[]}')) as string) as HomeworkReminderSettings;
  const used = new Set<number>();
  const rules = data.rules.filter((rule: HomeworkReminderRule): boolean => {
    if (!rule || !validReminderRule(rule) || used.has(reminderHours(rule))) return false;
    used.add(reminderHours(rule));
    return true;
  });
  return { enabled: data.enabled === true, rules };
}

export async function saveHomeworkReminderSettings(context: common.Context,
  settings: HomeworkReminderSettings): Promise<void> {
  const store = await preferences.getPreferences(context, 'homework-reminders');
  await store.put('settings', JSON.stringify(settings));
  await store.flush();
}

export async function allowHomeworkNotifications(context: common.UIAbilityContext): Promise<boolean> {
  const platform = currentPlatform();
  if (platform === 'harmony') {
    const adapter = await import('./HarmonyHomeworkReminders');
    return adapter.allowHarmonyHomeworkNotifications(context);
  }
  if (platform === 'android') {
    const adapter = await import('./AndroidHomeworkReminders');
    return adapter.allowAndroidHomeworkNotifications();
  }
  if (platform === 'ios') {
    const adapter = await import('./IOSBridge');
    return await adapter.iosCall('homeworkReminderPermission', undefined, 60000) === true;
  }
  return false;
}

export function syncHomeworkReminders(context: common.Context, tasks: DemoTask[],
  settings: HomeworkReminderSettings): Promise<string> {
  const requested: number = ++revision;
  publication = publication.then(async (): Promise<string> => {
    if (requested !== revision) return '';
    const platform = currentPlatform();
    // Android can deliver late under Doze. Keep any existing alarm whose task and rule still match.
    const events = planHomeworkReminders(tasks, settings, Date.now(), platform === 'android');
    if (platform === 'android') {
      const adapter = await import('./AndroidHomeworkReminders');
      return adapter.replaceAndroidHomeworkReminders(JSON.stringify(events));
    }
    if (platform === 'harmony') {
      const adapter = await import('./HarmonyHomeworkReminders');
      return adapter.replaceHarmonyHomeworkReminders(context, JSON.stringify(events));
    }
    if (platform === 'ios') {
      const adapter = await import('./IOSBridge');
      const notice = await adapter.iosCall('replaceHomeworkReminders', { json: JSON.stringify(events) });
      return typeof notice === 'string' ? notice : '';
    }
    return settings.enabled ? '当前设备无法安排系统通知' : '';
  }).catch((): string => '更新系统提醒失败，请检查系统通知权限后重试。');
  return publication;
}
