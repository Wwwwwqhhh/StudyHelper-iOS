import preferences from '@ohos.data.preferences';
import notificationManager from '@ohos.notificationManager';
import reminderAgentManager from '@ohos.reminderAgentManager';

export async function allowHarmonyHomeworkNotifications(context) {
  if (!await notificationManager.isNotificationEnabled()) {
    try { await notificationManager.requestEnableNotification(context); }
    catch { return false; }
  }
  return notificationManager.isNotificationEnabled();
}

async function persist(store, known) {
  await store.put('harmonyRegistrations', JSON.stringify(Array.from(known.values())));
  await store.flush();
}

export async function replaceHarmonyHomeworkReminders(context, json) {
  const events = JSON.parse(json);
  const store = await preferences.getPreferences(context, 'homework-reminders');
  const saved = JSON.parse(await store.get('harmonyRegistrations', '[]'));
  const desired = events.slice(0, 30);
  const known = new Map(saved.map(item => [item.key, item]));
  let notificationId = Number(await store.get('harmonyNotificationId', 20000));
  for (const item of saved) {
    if (desired.some(event => event.id === item.key && event.body === item.body)) continue;
    try { await reminderAgentManager.cancelReminder(item.id); }
    catch (error) { if (error.code !== 1700003) throw error; }
    known.delete(item.key);
    await persist(store, known);
  }
  if (desired.length > 0 && !await notificationManager.isNotificationEnabled()) return '请在系统设置中允许应用通知。';
  const slotType = notificationManager.SlotType.SERVICE_INFORMATION;
  if (desired.some(event => !known.has(event.id))) {
    const slots = await notificationManager.getSlots();
    if (!slots.some(slot => slot.type === slotType)) await notificationManager.addSlot(slotType);
  }
  for (const event of desired) {
    if (known.has(event.id)) continue;
    const seconds = Math.ceil((event.at - Date.now()) / 1000);
    if (seconds < 1) continue;
    // Every delivered notice needs its own ID, including two assignments with the same deadline.
    notificationId += 1;
    await store.put('harmonyNotificationId', notificationId);
    await store.flush();
    const reminder = {
      reminderType: reminderAgentManager.ReminderType.REMINDER_TYPE_TIMER,
      triggerTimeInSeconds: seconds, title: event.title, content: event.body, notificationId,
      ringDuration: 0, slotType,
      wantAgent: { pkgName: context.applicationInfo.name, abilityName: 'EntryAbility' }
    };
    try {
      const id = await reminderAgentManager.publishReminder(reminder);
      known.set(event.id, { key: event.id, body: event.body, id });
      await persist(store, known);
    } catch (error) {
      if (error.code === 201 || error.code === 1700002) {
        return known.size > 0 ? '已安排最近的提醒。系统限制了可同时安排的数量。' :
          '此鸿蒙设备暂未开放应用的后台提醒权限。';
      }
      throw error;
    }
  }
  return events.length > desired.length ? '已安排最近 30 条提醒。下次打开应用会补排后续提醒。' : '';
}
