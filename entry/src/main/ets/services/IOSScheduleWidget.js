import { iosCall, onIOSEvent } from './IOSBridge.js';

export async function publishIOSScheduleWidget(json, firstWeek) {
  try {
    if (json.length <= 4 * 1024 * 1024) return await iosCall('publishWidget', { json });
  } catch (error) {
    if (error?.message !== 'scheduleWidgetTooLarge') throw error;
  }
  if (!Number.isInteger(firstWeek) || firstWeek < 0) throw Error('无效的课表周次');
  const data = JSON.parse(json);
  data.firstWeek = firstWeek;

  data.lastWeek = Math.max(1, firstWeek) + 2;
  data.weeks = data.weeks.filter(item => item.week >= data.firstWeek && item.week <= data.lastWeek);
  await iosCall('publishWidget', { json: JSON.stringify(data) });
}
let binding, opening, handler, signalled = false;
function openPending() {
  signalled = true;
  if (!opening) {
    const work = (async () => {
      while (signalled) {
        signalled = false;
        const id = await iosCall('peekWidgetNavigation');
        if (typeof id !== 'string') throw Error('组件跳转信息无效');
        if (!id) continue;
        await handler(id.startsWith('next:'));
        await iosCall('ackWidgetNavigation', { id });
      }
    })();
    opening = work;
    work.then(() => {
      if (opening === work) opening = undefined;

      if (signalled) openPending().catch(() => console.warn('ScheduleWidget: pending iOS navigation retained'));
    }, () => { if (opening === work) opening = undefined; });
  }
  return opening;
}
export async function bindIOSScheduleWidget(open) {
  handler = open;
  if (!binding) binding = onIOSEvent('scheduleWidgetOpen', () => {
    openPending().catch(() => console.warn('ScheduleWidget: pending iOS navigation retained'));
  }).catch(error => { binding = undefined; throw error; });
  await binding;
  await openPending();
}
