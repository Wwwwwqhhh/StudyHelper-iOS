import test from 'node:test';
import assert from 'node:assert/strict';
import { api } from './course-agent-test-api.mjs';
import { readFile } from 'node:fs/promises';
import { stripTypeScriptTypes } from 'node:module';

async function loadService(file, names, dependencies) {
  const source = (await readFile(new URL('../entry/src/main/ets/' + file, import.meta.url), 'utf8'))
    .replace(/^import[\s\S]*?from\s+['"][^'"]+['"];?\r?\n/gm, '').replace(/^export default /gm, '').replace(/^export /gm, '');
  return new Function(...Object.keys(dependencies), stripTypeScriptTypes(source, { mode: 'transform' }) + '\nreturn {' + names.join(',') + '};')(...Object.values(dependencies));
}

function widgetFiles(files) {
  let tail = Promise.resolve();
  return { OpenMode: {}, accessSync: path => files.has(path), mkdirSync: path => files.set(path, ''),
    openSync: path => {
      if (!files.has(path)) files.set(path, '');
      const file = { fd: path, release: undefined, async lock() {
        const previous = tail; tail = new Promise(resolve => { file.release = resolve; }); await previous;
      } };
      return file;
    }, closeSync: file => file.release?.(), writeSync: (path, data) => files.set(path, data),
    readTextSync: path => { if (!files.has(path)) throw Error('missing'); return files.get(path); },
    renameSync: (from, to) => { files.set(to, files.get(from)); files.delete(from); },
    listFileSync: dir => [...files.keys()].filter(path => path.startsWith(dir + '/')).map(path => path.slice(dir.length + 1)) };
}

test('new widget can project a timetable imported before any widget cache existed', async () => {
  const schedule = { startDate: '2026-12-07', academicTerm: '秋季', entries: [{
    id: 'old-import', title: '数据库', teacher: '老师', location: 'A101', weekday: 1,
    startSection: 1, endSection: 2, weeks: [1, 2], weeksText: '', startTime: '', endTime: ''
  }] };
  let periods = [{ section: 1, startTime: '08:00', endTime: '08:45' }];
  const source = { readSchedule: async () => schedule,
    readCourseTimetable: async () => ({ name: '作息', periods, duration: 45, fixedDuration: true }) };
  const snapshot = await api.readScheduleWidgetSnapshot(source);
  assert.equal(snapshot.weeks[0].blocks[0].title, '数据库');
  assert.equal(snapshot.periods[0].startTime, '08:00');
  periods = [{ section: 1, startTime: '09:00', endTime: '09:45' }];
  assert.equal((await api.readScheduleWidgetSnapshot(source)).periods[0].startTime, '09:00');
  schedule.entries[0].title = '更新后的课程';
  assert.equal((await api.readScheduleWidgetSnapshot(source)).weeks[0].blocks[0].title, '更新后的课程');
});

test('cleared timetable replaces stale widget data with empty state', async () => {
  const snapshot = await api.readScheduleWidgetSnapshot({ readSchedule: async () => undefined,
    readCourseTimetable: async () => { throw Error('no schedule needs no timetable'); } });
  assert.deepEqual(snapshot, api.emptyScheduleWidgetSnapshot());
});

test('storage read failure is not converted to an empty timetable', async () => {
  await assert.rejects(api.readScheduleWidgetSnapshot({ readSchedule: async () => { throw Error('read failed'); } }), /read failed/);
});

test('Harmony form creation pulls an existing timetable without opening the App', async () => {
  const files = new Map(), updates = [];
  const context = { filesDir: '/private' };
  let current = { ...api.emptyScheduleWidgetSnapshot(), startDate: '2026-12-07', term: '原课表' };
  const service = await loadService('services/HarmonyScheduleWidget.ets',
    ['scheduleWidgetBinding', 'registerScheduleForm', 'refreshHarmonyScheduleWidget', 'publishHarmonyScheduleWidget'], {
      fs: widgetFiles(files), lockScheduleWidgetFile: file => file.lock(),
      emptyScheduleWidgetSnapshot: api.emptyScheduleWidgetSnapshot, scheduleWidgetView: api.scheduleWidgetView,
      courseToday: () => '2026-12-07', makeFormBindingData: (grid, nextGrid) => ({ grid, nextGrid }),
      updateScheduleForm: async (id, data) => { updates.push({ id, data }); }, readNativeScheduleWidget: async () => current
    });
  const { ScheduleFormAbility: Form } = await loadService('widget/ScheduleFormAbility.ets', ['ScheduleFormAbility'], {
    ...service, removeScheduleForm() {}, updateScheduleForm: async () => {},
    HarmonyFormExtension: class { formContext() { return context; } addedFormId() { return '123'; } }
  });
  const form = new Form();
  form.onAddForm({});
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(updates.at(-1).id, '123');
  assert.equal(JSON.parse(updates.at(-1).data.grid).term, '原课表');
  current = { ...current, term: '手动刷新后的课表' };
  form.onFormEvent('123', '{"message":"refreshSchedule"}');
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(JSON.parse(updates.at(-1).data.grid).term, '手动刷新后的课表');
  current = api.emptyScheduleWidgetSnapshot();
  form.onUpdateForm('123');
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(JSON.parse(updates.at(-1).data.grid).message, '打开课间学伴，导入你的课表');
});

test('independent App/form publishers cannot let a delayed old read overwrite a newer timetable', async () => {
  const files = new Map(), context = { filesDir: '/private' }, fs = widgetFiles(files);
  let current = { ...api.emptyScheduleWidgetSnapshot(), startDate: '2026-12-07', term: '旧课表' };
  let releaseRead, startedRead;
  const started = new Promise(resolve => { startedRead = resolve; });
  const deps = { fs, lockScheduleWidgetFile: file => file.lock(), emptyScheduleWidgetSnapshot: api.emptyScheduleWidgetSnapshot,
    scheduleWidgetView: api.scheduleWidgetView, courseToday: () => '2026-12-07',
    makeFormBindingData: (grid, nextGrid) => ({ grid, nextGrid }), updateScheduleForm: async () => {} };
  const load = readNativeScheduleWidget => loadService('services/HarmonyScheduleWidget.ets',
    ['refreshHarmonyScheduleWidget'], { ...deps, readNativeScheduleWidget });
  const form = await load(async () => {
    const old = current; startedRead(); await new Promise(resolve => { releaseRead = resolve; }); return old;
  });
  const app = await load(async () => current);
  const pendingOld = form.refreshHarmonyScheduleWidget(context);
  await started;
  current = { ...current, term: '新课表' };
  const pendingNew = app.refreshHarmonyScheduleWidget(context);
  await new Promise(resolve => setImmediate(resolve));
  releaseRead();
  await Promise.all([pendingOld, pendingNew]);
  assert.equal(JSON.parse(files.get('/private/schedule-widget-v1.json')).term, '新课表');
});

test('restore/import/clear and saved lesson times notify widgets with updated state', async () => {
  const { CourseActions } = await loadService('application/CourseActions.ets', ['CourseActions'], {
    courseScheduleFocus: api.courseScheduleFocus
  });
  const publications = [];
  const times = { name: '更新作息', fixedDuration: true, duration: 45, periods: [] };
  const host = { courseStartDate: '', courseEntries: [], courseTerm: '', alive: true,
    canWrite: () => true, repository: { saveCourseTimetable: async () => times }, showNotice() {},
    onScheduleChanged() { publications.push({ start: this.courseStartDate, entries: this.courseEntries, times: this.courseTimetable }); } };
  CourseActions.applySchedule(host, { importId: 'existing', startDate: '2026-12-07', academicTerm: '秋季', entries: [{ title: '旧课表课程' }] });
  assert.equal(publications.at(-1).entries[0].title, '旧课表课程');
  await CourseActions.saveCourseTimes(host, times);
  assert.equal(publications.at(-1).times, times);
  CourseActions.applySchedule(host, undefined);
  assert.equal(publications.at(-1).start, '');
  assert.deepEqual(publications.at(-1).entries, []);
});
