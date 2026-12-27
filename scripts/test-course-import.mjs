import assert from 'node:assert/strict';
import test from 'node:test';
import { readFile } from 'node:fs/promises';
import { stripTypeScriptTypes } from 'node:module';
import { DatabaseSync } from 'node:sqlite';

let source = '';
for (const path of ['models/StudyModels.ets', 'models/StudyPersistenceModels.ets',
  'models/CourseImportModels.ets', 'services/CourseTimetableService.ets', 'services/CourseScheduleDate.ets', 'services/CourseImportService.ets',
  'services/WrongQuestionAnalysisService.ets', 'services/StudyDatabaseAccess.ets', 'services/CourseScheduleStore.ets', 'services/WrongQuestionStore.ets','services/StudyRepository.ets']) {
  source += (await readFile(new URL('../entry/src/main/ets/' + path, import.meta.url), 'utf8'))
    .replace(/^import[\s\S]*?from\s+['"][^'"]+['"];?\r?\n/gm, '') + '\n';
}
const api = await import('data:text/javascript;base64,' +
  Buffer.from(stripTypeScriptTypes(source, { mode: 'transform' })).toString('base64'));

for (const [input, expected] of [
  ['1-4周', [1, 2, 3, 4]], ['1，3、5-6周', [1, 3, 5, 6]], ['1-8周(单)', [1, 3, 5, 7]],
  ['2-8周（双）', [2, 4, 6, 8]], ['1-8周(单),10-16周(双)', [1, 3, 5, 7, 10, 12, 14, 16]],
  ['1-3周,2-4周', [1, 2, 3, 4]], ['第1至3周', [1, 2, 3]]
]) test('week parsing: ' + input, () => assert.deepEqual(api.parseCourseWeeks(input), expected));
for (const input of ['', '0-8周', '9-2周', '1-99周', '1-8周(单双)', '第一周', '1,,3周', 'NaN']) {
  test('reject ambiguous weeks: ' + input, () => assert.throws(() => api.parseCourseWeeks(input)));
}
for (const [input, expected] of [
  ['1-2', [[1, 2]]], ['0102', [[1, 2]]], ['030506', [[3, 3], [5, 6]]],
  ['第3节', [[3, 3]]], ['1-2,5-6', [[1, 2], [5, 6]]], ['1,2,2,3', [[1, 3]]]
]) test('section parsing: ' + input, () => assert.deepEqual(api.parseCourseSections(input), expected.map(([start, end]) => ({ start, end }))));
for (const input of ['', '0', '31', '8-2', '1,', 'bad']) {
  test('reject invalid sections: ' + input, () => assert.throws(() => api.parseCourseSections(input)));
}
for (const [start, date, expected] of [
  ['2026-09-09', '2026-09-07', 0], ['2026-09-09', '2026-09-09', 1],
  ['2026-09-09', '2026-09-13', 1], ['2026-09-09', '2026-09-14', 2],
  ['2026-09-09', '2026-09-16', 2], ['2026-09-13', '2026-09-14', 2],
  ['2026-09-14', '2026-09-20', 1], ['2026-12-30', '2027-01-04', 2],
  ['2028-02-29', '2028-03-06', 2]
]) test('natural week: ' + start + '/' + date, () => assert.equal(api.courseTeachingWeek(start, date), expected));
for (const input of ['', '2026-02-29', '2026-13-01', '2026-04-31', '2026-9-9', '1899-01-01']) {
  test('reject invalid date: ' + input, () => assert.throws(() => api.courseDateDay(input)));
}
test('school day uses Shanghai rather than device timezone', () => {
  assert.equal(api.courseToday(Date.UTC(2026, 8, 8, 16, 1)), '2026-09-09');
  assert.equal(api.courseDateForWeek('2026-09-09', 2, 1), '2026-09-14');
});

function envelope(entries = [rawEntry()]) {
  return { version: 1, requestId: 'read-test', system: 'zhengfang_new', origin: 'https://school.example',
    ok: true, error: '', academicTerm: '2026 / 秋', entries };
}
function rawEntry(overrides = {}) {
  return { title: '数据库原理', teacher: '匿名教师', location: '教学楼 101', weekday: '3',
    sections: '1-2', weeks: '1-16周', startTime: '', endTime: '', ...overrides };
}
function parse(value) { return api.parseCourseImport(JSON.stringify(value), 'read-test', 'zhengfang_new', 'https://school.example'); }
test('direct and JSON-quoted browser results normalize identically', () => {
  const text = JSON.stringify(envelope());
  assert.deepEqual(api.parseCourseImport(JSON.stringify(text), 'read-test', 'zhengfang_new', 'https://school.example'), parse(envelope()));
});
test('non-contiguous sections split and exact duplicates are removed', () => {
  const draft = parse(envelope([rawEntry({ sections: '1-2,5-6' }), rawEntry({ sections: '1-2,5-6' })]));
  assert.equal(draft.entries.length, 2);
  assert.equal(draft.duplicateCount, 2);
});
test('same title on different weekdays or in different rooms is retained', () => {
  const draft = parse(envelope([rawEntry(), rawEntry({ weekday: '4' }), rawEntry({ location: '实验楼 202' })]));
  assert.equal(draft.entries.length, 3);
  assert.equal(draft.warnings.length, 1);
});
test('missing weeks or sections are errors rather than guessed values', () => {
  const draft = parse(envelope([rawEntry({ weeks: '' }), rawEntry({ sections: '' })]));
  assert.equal(draft.entries.length, 0);
  assert.equal(draft.errors.length, 2);
});
test('empty course response cannot clear an existing schedule', () => assert.equal(parse(envelope([])).errors.length, 1));
for (const changes of [{ requestId: 'old' }, { system: 'qiangzhi' }, { origin: 'https://other.example' },
  { version: 2 }, { entries: null }, { academicTerm: 42 }]) {
  test('reject stale/invalid envelope: ' + JSON.stringify(changes), () => assert.throws(() => parse({ ...envelope(), ...changes })));
}
for (const url of ['javascript:alert(1)', 'file:///tmp/a', 'data:text/html,test', '', 'https://user:pass@example.com',
  'https://example.com:99999', 'https://example.com/with space']) {
  test('reject unsafe address: ' + url, () => assert.throws(() => api.normalizeCourseUrl(url)));
}
test('SSO query is preserved and only origin is extracted', () => {
  const url = 'https://sso.hdu.edu.cn/login?service=https%3A%2F%2Fi.hdu.edu.cn%2Fsopcb%2F';
  assert.equal(api.normalizeCourseUrl(url), url);
  assert.equal(api.courseUrlOrigin(url), 'https://sso.hdu.edu.cn');
  assert.equal(api.courseUrlOrigin('https://school.example?ticket=private'), 'https://school.example');
  assert.equal(api.courseUrlOrigin('https://school.example:443/a'), 'https://school.example');
  assert.equal(api.courseUrlOrigin('http://school.example:080/a'), 'http://school.example');
});
test('UTF-8 byte limit is enforced rather than only character count', () => {
  assert.throws(() => api.unwrapCourseScriptResult('课'.repeat(750000)), /2 MiB/);
});
test('expanded non-contiguous arrangements cannot exceed the entry limit', () => {
  const entries = Array.from({length: 150}, (_, i) => rawEntry({title:'课程'+i, sections:'1,3,5,7,9,11,13,15,17,19,21,23,25,27,29'}));
  assert.throws(() => parse(envelope(entries)), /2000/);
});
test('first-week dates before opening are excluded, with no clock-time guesses', () => {
  const draft = parse(envelope([rawEntry({ weekday: '1' }), rawEntry({ weekday: '3' })]));
  assert.equal(api.courseViewForDate(draft.entries, '2026-09-09', '2026-09-07').length, 0);
  const views = api.courseViewForDate(draft.entries, '2026-09-09', '2026-09-09');
  assert.equal(views.length, 1);
  assert.equal(views[0].start, '第1节');
});
function harness(version = 0) {
  const db = new DatabaseSync(':memory:');
  db.exec('PRAGMA user_version = ' + version);
  const port = {
    fail: false,
    failSql: '',
    async execute(sql, args) {
      if (this.fail && sql.startsWith('INSERT INTO schedule_entries')) throw new Error('injected');
      if (this.failSql === sql) throw new Error('injected SQL failure');
      db.prepare(sql).run(...args);
    },
    async query(sql, args) { return db.prepare(sql).all(...args); },
    async begin() { db.exec('BEGIN'); }, async commit() { db.exec('COMMIT'); }, async rollback() { db.exec('ROLLBACK'); }
  };
  return { db, port, repository: new api.StudyRepository(port) };
}
test('v1 migration preserves tasks and conversations while adding schedule tables', async () => {
  const h = harness();
  await h.repository.initialize([{ id: 'old', title: '原作业', course: '数据库', deadline: '', done: false }]);
  const conversation = await h.repository.createSession('demo', '', []);
  h.db.exec('DROP TRIGGER homework_score_insert;DROP TRIGGER homework_score_update;ALTER TABLE tasks DROP COLUMN status;ALTER TABLE tasks DROP COLUMN published;ALTER TABLE tasks DROP COLUMN score;ALTER TABLE tasks DROP COLUMN source;ALTER TABLE tasks DROP COLUMN last_synced_at;DROP TABLE current_schedule; DROP TABLE schedule_entries; PRAGMA user_version = 1');
  await h.repository.initialize([]);
  assert.equal(h.db.prepare('PRAGMA user_version').get().user_version, 8);
  assert.equal((await h.repository.listTasks())[0].title, '原作业');
  assert.equal((await h.repository.listSessions())[0].id, conversation.session.id);
  assert.equal(await h.repository.readSchedule(), undefined);
  h.db.close();
});
test('replacement persists original Wednesday and a failed replacement rolls back', async () => {
  const h = harness();
  await h.repository.initialize([]);
  const draft = parse(envelope());
  const saved = await h.repository.replaceSchedule(draft, '2026-09-09');
  assert.deepEqual(await h.repository.readSchedule(), saved);
  h.port.fail = true;
  await assert.rejects(h.repository.replaceSchedule(parse(envelope([rawEntry({ title: '替换失败' })])), '2026-09-10'));
  assert.deepEqual(await h.repository.readSchedule(), saved);
  h.port.fail = false;
  await h.repository.replaceSchedule(draft, '2026-09-09');
  assert.equal((await h.repository.readSchedule()).entries.length, 1);
  await assert.rejects(h.repository.replaceSchedule(draft, ''));
  await assert.rejects(h.repository.replaceSchedule(parse(envelope([rawEntry({ weeks: '' })])), '2026-09-09'));
  assert.equal((await h.repository.readSchedule()).startDate, '2026-09-09');
  h.db.close();
});

test('clearing removes only course data, persists across initialization and permits a new import', async () => {
  const h = harness();
  await h.repository.initialize([{ id: 'keep-task', title: '保留作业', course: '', deadline: '', done: false }]);
  await h.repository.createSession('demo', '', [{ id: 1, role: 'assistant', text: '保留消息' }]);
  await h.repository.replaceSchedule(parse(envelope()), '2026-09-09');
  const tables = ['tasks', 'sessions', 'messages', 'app_state'];
  const before = tables.map(table => h.db.prepare('SELECT * FROM ' + table).all());
  await h.repository.clearSchedule();
  assert.equal(await h.repository.readSchedule(), undefined);
  assert.equal(h.db.prepare('SELECT COUNT(*) AS n FROM schedule_entries').get().n, 0);
  assert.equal(h.db.prepare('SELECT COUNT(*) AS n FROM current_schedule').get().n, 0);
  assert.deepEqual(tables.map(table => h.db.prepare('SELECT * FROM ' + table).all()), before);
  await h.repository.clearSchedule();
  await h.repository.initialize([]);
  assert.equal(await h.repository.readSchedule(), undefined);
  await h.repository.replaceSchedule(parse(envelope()), '2026-09-10');
  assert.equal((await h.repository.readSchedule()).startDate, '2026-09-10');
  h.db.close();
});

test('a failed clear rolls back both course tables and the operation queue recovers', async () => {
  const h = harness();
  await h.repository.initialize([]);
  const saved = await h.repository.replaceSchedule(parse(envelope()), '2026-09-09');
  h.port.failSql = 'DELETE FROM current_schedule';
  await assert.rejects(h.repository.clearSchedule());
  assert.deepEqual(await h.repository.readSchedule(), saved);
  h.port.failSql = '';
  await h.repository.clearSchedule();
  assert.equal(await h.repository.readSchedule(), undefined);
  h.db.close();
});

test('clearing and importing share the same serialized transaction queue', async () => {
  const h = harness();
  await h.repository.initialize([]);
  const draft = parse(envelope());
  await h.repository.replaceSchedule(draft, '2026-09-09');
  await Promise.all([h.repository.clearSchedule(), h.repository.replaceSchedule(draft, '2026-09-10')]);
  assert.equal((await h.repository.readSchedule()).startDate, '2026-09-10');
  await Promise.all([h.repository.replaceSchedule(draft, '2026-09-11'), h.repository.clearSchedule()]);
  assert.equal(await h.repository.readSchedule(), undefined);
  h.db.close();
});
