import { iosCall, onIOSEvent } from './IOSBridge.js';

export function bindIOSPageEvents(back, keyboard, refresh, inset) {
  let active = true;
  const subscriptions = [];
  function dispose() {
    active = false;
    for (const remove of subscriptions.splice(0)) remove();
  }
  async function listen(topic, callback) {
    const remove = await onIOSEvent(topic, value => {
      if (active) callback(value);
    });
    if (active) subscriptions.push(remove);
    else remove();
  }
  const tasks = [
    listen('pageBack', back),
    listen('pageKeyboard', state => keyboard(state === 'shown'))
  ];
  if (refresh) tasks.push(listen('scheduleWidgetRefresh', refresh));
  if (inset) {
    // Subscribe before sampling so rotation cannot be lost during startup.
    let changed = false;
    function update(value) {
      const top = Number(value);
      if (active && Number.isFinite(top) && top >= 0) inset(top);
    }
    listen('pageTopInset', value => {
      changed = true;
      update(value);
    }).then(async () => {
      if (!active) return;
      const initial = await iosCall('pageTopInset');
      if (!changed) update(initial);
    }).catch(() => console.warn('iOS safe area unavailable'));
  }
  Promise.all(tasks).catch(() => {
    dispose();
    console.warn('iOS page events unavailable');
  });
  return dispose;
}
