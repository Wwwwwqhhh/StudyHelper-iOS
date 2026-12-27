import fs from '@ohos.file.fs';
import { common } from '@kit.AbilityKit';
import { emptyScheduleWidgetSnapshot, ScheduleWidgetSnapshot, scheduleWidgetView } from './ScheduleWidgetData';
import { courseToday } from './CourseScheduleDate';
import { FormBindingData, lockScheduleWidgetFile, makeFormBindingData, updateScheduleForm } from '../widget/HarmonyFormKit';
import { readNativeScheduleWidget } from './NativeStudyDatabase';

const SNAPSHOT_FILE: string = '/schedule-widget-v1.json';
const FORMS_DIRECTORY: string = '/schedule-widget-forms';
let publication: Promise<void> = Promise.resolve();
export async function refreshHarmonyScheduleWidget(context: common.Context): Promise<void> {
  await publishHarmonyScheduleWidget(context);
}

export function scheduleWidgetBinding(context: common.Context): FormBindingData {
  let snapshot: ScheduleWidgetSnapshot = emptyScheduleWidgetSnapshot();
  try {
    const saved = JSON.parse(fs.readTextSync(context.filesDir + SNAPSHOT_FILE)) as ScheduleWidgetSnapshot;
    if (saved.version === 1) snapshot = saved;
  } catch {

  }
  const today: string = courseToday();
  return makeFormBindingData(JSON.stringify(scheduleWidgetView(snapshot, today)),
    JSON.stringify(scheduleWidgetView(snapshot, today, true)));
}

export function registerScheduleForm(context: common.Context, formId: string): void {
  if (!/^\d+$/.test(formId)) return;
  const directory: string = context.filesDir + FORMS_DIRECTORY;
  try {
    if (!fs.accessSync(directory)) fs.mkdirSync(directory, true);
    const file: fs.File = fs.openSync(directory + '/' + formId, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY);
    fs.closeSync(file);
  } catch {
    console.warn('ScheduleWidget: failed to register form');
  }
}

export function removeScheduleForm(context: common.Context, formId: string): void {
  if (!/^\d+$/.test(formId)) return;
  const path: string = context.filesDir + FORMS_DIRECTORY + '/' + formId;
  try {
    if (fs.accessSync(path)) fs.unlinkSync(path);
  } catch {
    console.warn('ScheduleWidget: failed to unregister form');
  }
}


export function publishHarmonyScheduleWidget(context: common.Context): Promise<void> {
  const result: Promise<void> = publication.then(() => publishStoredSchedule(context));
  publication = result.catch(() => {});
  return result;
}

async function publishStoredSchedule(context: common.Context): Promise<void> {


  const lock: fs.File = fs.openSync(context.filesDir + '/schedule-widget.lock', fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE);
  try {
    await lockScheduleWidgetFile(lock);
    const snapshot: ScheduleWidgetSnapshot = await readNativeScheduleWidget(context);
    await writeScheduleWidget(context, JSON.stringify(snapshot));
  } finally {

    fs.closeSync(lock);
  }
}

async function writeScheduleWidget(context: common.Context, json: string): Promise<void> {
  const path: string = context.filesDir + SNAPSHOT_FILE;

  const temporary: string = path + '.' + Date.now().toString() + '-' + Math.floor(Math.random() * 1000000000).toString() + '.tmp';
  const file: fs.File = fs.openSync(temporary, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
  try {
    fs.writeSync(file.fd, json);
  } finally {
    fs.closeSync(file);
  }
  fs.renameSync(temporary, path);
  const directory: string = context.filesDir + FORMS_DIRECTORY;
  if (!fs.accessSync(directory)) return;
  const data: FormBindingData = scheduleWidgetBinding(context);
  await Promise.allSettled(fs.listFileSync(directory)
    .filter((formId: string): boolean => /^\d+$/.test(formId))
    .map((formId: string): Promise<void> => updateScheduleForm(formId, data)));
}
