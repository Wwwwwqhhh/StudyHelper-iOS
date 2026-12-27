import bridge from '@arkui-x.bridge';

let channel;
let registration;
let openSchedule;

function getChannel() {
  if (!channel) channel = bridge.createBridge('StudyHelperScheduleWidget');
  return channel;
}

async function takeRequest() {
  if (await getChannel().callMethod('takeScheduleWidgetOpen') === true) openSchedule?.();
}

export async function bindAndroidScheduleWidget(onOpen) {
  openSchedule = onOpen;
  if (!registration) {
    registration = getChannel().registerMethod({
      name: 'scheduleWidgetOpen',
      method: () => { takeRequest().catch(() => {}); return ''; }
    }).catch(error => { registration = undefined; throw error; });
  }
  await registration;
  await takeRequest();
}

export async function publishAndroidScheduleWidget(snapshot) {
  if (await getChannel().callMethod('publishScheduleWidget', snapshot) !== 'ok') {
    throw new Error('Schedule widget update failed');
  }
}
