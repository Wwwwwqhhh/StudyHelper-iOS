import { common } from '@kit.AbilityKit';
import { currentPlatform } from './CurrentPlatform';
import { ScheduleWidgetSnapshot } from './ScheduleWidgetData';
import { courseTeachingWeek, courseToday } from './CourseScheduleDate';

let publication: Promise<void> = Promise.resolve();

export function publishScheduleWidget(context: common.Context, snapshot: ScheduleWidgetSnapshot,
  onFailure?: () => void): void {
  const platform = currentPlatform();
  if (platform === 'unsupported') return;
  publication = publication.then(async (): Promise<void> => {
    const json: string = JSON.stringify(snapshot);
    if (platform === 'ios') {
      const ios = await import('./IOSScheduleWidget');
      await ios.publishIOSScheduleWidget(json, snapshot.startDate ? courseTeachingWeek(snapshot.startDate, courseToday()) : 0);
    } else if (platform === 'android') {
      const android = await import('./AndroidScheduleWidget');
      await android.publishAndroidScheduleWidget(json);
    } else if (platform === 'harmony') {
      const harmony = await import('./HarmonyScheduleWidget');
      await harmony.publishHarmonyScheduleWidget(context);
    }
  }).catch((error: Error) => {
    console.warn('ScheduleWidget: snapshot publication failed: ' + error.message);
    onFailure?.();
  });
}

export function requestScheduleWidgetOpen(): void {
  AppStorage.setOrCreate('scheduleWidgetRequested', true);
}

export function bindScheduleWidgetNavigation(): void {
  if (currentPlatform() === 'ios') {
    import('./IOSScheduleWidget').then(ios => ios.bindIOSScheduleWidget((nextWeek: boolean) => {
      AppStorage.setOrCreate('iosScheduleWidgetNextWeek', nextWeek);
      requestScheduleWidgetOpen();
    }))
      .catch(() => { console.warn('ScheduleWidget: iOS navigation unavailable'); });
    return;
  }
  if (currentPlatform() === 'android') {
    import('./AndroidScheduleWidget').then(android => android.bindAndroidScheduleWidget(requestScheduleWidgetOpen))
      .catch(() => { console.warn('ScheduleWidget: native navigation unavailable'); });
  }
}
