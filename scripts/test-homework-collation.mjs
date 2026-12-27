import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { stripTypeScriptTypes } from 'node:module';
import vm from 'node:vm';

const source = (await readFile(new URL('../entry/src/main/ets/services/HomeworkPresentation.ets', import.meta.url), 'utf8'))
  .replace(/^import .*;\r?\n/gm, '').replace(/^export /gm, '');
function androidSorting() {
  const context = vm.createContext({});
  // Reproduce the actual phone's RangeError without altering the host test runner's prototypes.
  vm.runInContext(`String.prototype.localeCompare = function () { throw new RangeError('invalid collation'); };`, context);
  vm.runInContext(stripTypeScriptTypes(source, { mode: 'transform' }) + '\nglobalThis.sortHomework = sortedHomework;', context);
  return context.sortHomework;
}
const task = (id, course, extra = {}) => ({ id, title: id, course, deadline: '未设置截止时间', status: 'pending', done: false, ...extra });
test('Android without collation data can display tied-deadline homework across courses and IDs', () => {
  const sort = androidSorting();
  const tasks = [task('b', '数据库'), task('a', '数据库'), task('c', '编译原理')];
  const result = sort(tasks, Date.now());
  assert.deepEqual(Array.from(result, item => item.id), ['a', 'b', 'c']);
  assert.deepEqual(tasks.map(item => item.id), ['b', 'a', 'c'], 'sorting must not mutate the stored input');
});
test('Android collation fallback preserves status/source/deadline priority and handles clear/re-add', () => {
  const sort = androidSorting(), now = Date.parse('2026-12-06T00:00:00Z');
  const items = [task('done', '课程', { status: 'completed', done: true }),
    task('remote', '课程', { source: 'chaoxing' }), task('review', '课程', { status: 'awaiting_review' }),
    task('late', '课程', { deadline: '2026-12-08 12:00' }), task('early', '课程', { deadline: '2026-12-07 12:00' }),
    task('no-date', '课程')];
  assert.deepEqual(Array.from(sort(items, now), item => item.id), ['early', 'late', 'no-date', 'remote', 'review', 'done']);
  assert.equal(sort([], now).length, 0);
  assert.deepEqual(Array.from(sort([task('new', '课程'), task('old', '课程')], now), item => item.id), ['new', 'old']);
});
