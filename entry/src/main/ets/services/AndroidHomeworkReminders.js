import bridge from '@arkui-x.bridge';

let channel;
function connection() {
  if (!channel) channel = bridge.createBridge('StudyHelperHomeworkReminder');
  return channel;
}

export async function allowAndroidHomeworkNotifications() {
  let result = await connection().callMethod('requestNotifications');
  for (let checks = 0; result === 'pending' && checks < 120; checks++) {
    await new Promise(resolve => setTimeout(resolve, 400));
    result = await connection().callMethod('notificationPermission');
  }
  return result === 'allowed';
}

export async function replaceAndroidHomeworkReminders(json) {
  const response = await connection().callMethod('replaceReminders', json);
  if (typeof response !== 'string') throw new Error('Android reminder update failed');
  return response;
}
