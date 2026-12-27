import assert from 'node:assert/strict';
import test from 'node:test';
import { DatabaseSync } from 'node:sqlite';
import { readFile, mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { stripTypeScriptTypes } from 'node:module';

const parts = [];
for (const path of ['models/StudyModels.ets', 'models/AIChatModels.ets', 'models/StudyPersistenceModels.ets',
  'models/CourseImportModels.ets', 'services/CourseTimetableService.ets', 'services/CourseScheduleDate.ets',
  'services/WrongQuestionAnalysisService.ets', 'services/StudyDatabaseAccess.ets', 'services/CourseScheduleStore.ets', 'services/WrongQuestionStore.ets','services/StudyRepository.ets', 'services/StudyHistoryContext.ets']) {
  parts.push((await readFile(new URL('../entry/src/main/ets/' + path, import.meta.url), 'utf8'))
    .replace(/^import\s+.*from\s+['"].*['"];?\r?\n/gm, ''));
}
const { StudyRepository, createRestoredContext } = await import('data:text/javascript;base64,' +
  Buffer.from(stripTypeScriptTypes(parts.join('\n'), { mode: 'transform' })).toString('base64'));

function adapter(db) {
  return {
    fail: undefined,
    async execute(sql, args) {
      if (this.fail?.(sql)) throw new Error('Injected write failure');
      db.prepare(sql).run(...args);
    },
    async query(sql, args) { return db.prepare(sql).all(...args); },
    async begin() { db.exec('BEGIN'); },
    async commit() { db.exec('COMMIT'); },
    async rollback() { db.exec('ROLLBACK'); }
  };
}
function task(id = 'one') {
  return { id, title: '数据库作业', course: '数据库', deadline: '2026-10-23 18:00', done: false, status:'pending', published:'', score:undefined, source:'', lastSyncedAt:undefined };
}
function message(id, role, text) { return { id, role, text, createdAt: 1000 + id }; }
async function harness(seed = [task()]) {
  const db = new DatabaseSync(':memory:');
  const port = adapter(db);
  const repository = new StudyRepository(port);
  await repository.initialize(seed);
  return { db, port, repository };
}
async function session(h, mode = 'demo') {
  return h.repository.createSession(mode, '', [message(1, 'assistant', '欢迎')]);
}
async function turn(h, id, sequence, text = '问题') {
  await h.repository.appendUserMessage(id, message(sequence, 'user', text));
  await h.repository.completeTurn(id, sequence, message(sequence + 1, 'assistant', '回答'), true, 0, false);
}

test('tutoring state survives reopening and is committed atomically with the answer', async () => {
  const h = await harness();
  const lesson = await h.repository.createSession('cloud', 'test-model', [message(1, 'assistant', '想学什么？')], true);
  assert.equal(lesson.session.tutoring, true);
  const id = lesson.session.id;
  const initial = await h.repository.readTutoringState(id);
  await h.repository.appendUserMessage(id, message(2, 'user', '链式法则'));
  const next = JSON.stringify({ ...JSON.parse(initial), topic: '链式法则', phase: 'checking' });
  h.port.fail = sql => sql.startsWith('UPDATE app_state SET value');
  await assert.rejects(h.repository.completeTurn(id, 2, message(3, 'assistant', '先看复合函数'), true, 0, false, next));
  assert.equal(await h.repository.readTutoringState(id), initial);
  assert.equal(h.db.prepare('SELECT COUNT(*) AS n FROM messages WHERE session_id=? AND id=3').get(id).n, 0);
  h.port.fail = undefined;
  await h.repository.completeTurn(id, 2, message(3, 'assistant', '先看复合函数'), true, 0, false, next);
  assert.equal((await h.repository.openSession(id)).session.tutoring, true);
  assert.equal(await h.repository.readTutoringState(id), next);
  await h.repository.deleteSession(id);
  assert.equal(await h.repository.readTutoringState(id), undefined);
  h.db.close();
});

test('first initialization seeds once; deleting all tasks does not resurrect them', async () => {
  const h = await harness();
  await h.repository.initialize([task('another')]);
  assert.equal((await h.repository.listTasks()).length, 1);
  await h.repository.deleteTask('one');
  await h.repository.initialize([task()]);
  assert.deepEqual(await h.repository.listTasks(), []);
  h.db.close();
});

test('task add, edit, completion and deletion persist in the actual SQLite tables', async () => {
  const h = await harness([]);
  const value = task();
  await h.repository.addTask(value);
  value.title = '修改后的标题';
  value.done = true; value.status = 'completed'; value.score = 88;
  await h.repository.updateTask(value);
  assert.deepEqual(await h.repository.listTasks(), [value]);
  await h.repository.deleteTask(value.id);
  assert.equal((await h.repository.listTasks()).length, 0);
  h.db.close();
});

test('invalid or duplicate task does not replace an existing task', async () => {
  const h = await harness();
  await assert.rejects(h.repository.addTask(task()));
  const bad = task('bad');
  bad.title = ' '.repeat(3);
  await assert.rejects(h.repository.addTask(bad));
  assert.deepEqual(await h.repository.listTasks(), [task()]);
  h.db.close();
});

test('parameter binding preserves SQL-looking text instead of executing it', async () => {
  const h = await harness([]);
  const value = task();
  value.title = "x'); DROP TABLE tasks; --";
  await h.repository.addTask(value);
  assert.equal((await h.repository.listTasks())[0].title, value.title);
  h.db.close();
});

test('sessions remain isolated and selecting one restores the active session', async () => {
  const h = await harness();
  const first = await session(h);
  const second = await session(h, 'cloud');
  await turn(h, first.session.id, 2, '第一场对话');
  await h.repository.openSession(first.session.id);
  assert.equal(await h.repository.getActiveSessionId(), first.session.id);
  assert.equal((await h.repository.openSession(second.session.id)).messages.length, 1);
  const loaded = await h.repository.openSession(first.session.id);
  assert.equal(loaded.session.title, '第一场对话');
  assert.equal(loaded.messages[1].status, 'answered');
  assert.equal(loaded.messages[2].text, '回答');
  h.db.close();
});

test('long Unicode messages exceed Preferences single-value size without truncation', async () => {
  const h = await harness();
  const s = await session(h);
  const text = '学习📝'.repeat(5000);
  await h.repository.appendUserMessage(s.session.id, message(2, 'user', text));
  await h.repository.completeTurn(s.session.id, 2, message(3, 'assistant', text), true, 0, false);
  assert.equal((await h.repository.openSession(s.session.id)).messages[2].text, text);
  h.db.close();
});

test('latest-50 pagination retrieves the entire history without gaps or duplicates', async () => {
  const h = await harness();
  const s = await session(h);
  for (let index = 2; index < 122; index += 2) await turn(h, s.session.id, index);
  const latest = await h.repository.openSession(s.session.id);
  assert.equal(latest.session.messageCount, 121);
  assert.equal(latest.messages.length, 50);
  const middle = await h.repository.loadOlderMessages(s.session.id, latest.messages[0].id);
  const earliest = await h.repository.loadOlderMessages(s.session.id, middle[0].id);
  const ids = earliest.concat(middle, latest.messages).map(item => item.id);
  assert.deepEqual(ids, Array.from({ length: 121 }, (_, index) => index + 1));
  h.db.close();
});

test('deleting a session removes its messages and active pointer, not tasks or other sessions', async () => {
  const h = await harness();
  const first = await session(h);
  const second = await session(h);
  await turn(h, second.session.id, 2);
  await h.repository.deleteSession(second.session.id);
  assert.equal(await h.repository.getActiveSessionId(), '');
  assert.equal(h.db.prepare('SELECT COUNT(*) AS n FROM messages WHERE session_id = ?').get(second.session.id).n, 0);
  assert.equal((await h.repository.listSessions())[0].id, first.session.id);
  assert.equal((await h.repository.listTasks()).length, 1);
  await assert.rejects(h.repository.openSession(second.session.id));
  h.db.close();
});

test('failed turn persistence rolls back both the answer and the user status; queue recovers', async () => {
  const h = await harness();
  const s = await session(h);
  await h.repository.appendUserMessage(s.session.id, message(2, 'user', '问题'));
  h.port.fail = sql => sql.startsWith('UPDATE sessions');
  await assert.rejects(h.repository.completeTurn(s.session.id, 2, message(3, 'assistant', '回答'), true, 0, false));
  const loaded = await h.repository.openSession(s.session.id);
  assert.equal(loaded.messages.length, 2);
  assert.equal(loaded.messages[1].status, 'pending');
  h.port.fail = undefined;
  await h.repository.completeTurn(s.session.id, 2, message(3, 'assistant', '回答'), true, 0, false);
  assert.equal((await h.repository.openSession(s.session.id)).messages.length, 3);
  h.db.close();
});

test('failed session deletion rolls back and preserves the conversation', async () => {
  const h = await harness();
  const s = await session(h);
  h.port.fail = sql => sql.startsWith('DELETE FROM sessions');
  await assert.rejects(h.repository.deleteSession(s.session.id));
  assert.equal((await h.repository.openSession(s.session.id)).messages.length, 1);
  h.db.close();
});

test('interrupted requests become interrupted on restart and late replies cannot be inserted', async () => {
  const h = await harness();
  const s = await session(h);
  await h.repository.appendUserMessage(s.session.id, message(2, 'user', '未完成问题'));
  await h.repository.initialize([]);
  assert.equal((await h.repository.openSession(s.session.id)).messages[1].status, 'interrupted');
  await assert.rejects(h.repository.completeTurn(s.session.id, 2, message(3, 'assistant', '迟到回答'), true, 0, false));
  h.db.close();
});

test('demo confirmation is atomic and cannot create duplicates; cancellation adds no task', async () => {
  const h = await harness([]);
  const s = await session(h);
  await h.repository.appendUserMessage(s.session.id, message(2, 'user', '作业'));
  await h.repository.completeTurn(s.session.id, 2, message(3, 'assistant', '确认'), true, 2, true);
  await h.repository.confirmDemoTask(s.session.id, task(), message(4, 'assistant', '已添加'));
  await assert.rejects(h.repository.confirmDemoTask(s.session.id, task('duplicate'), message(5, 'assistant', '重复')));
  assert.equal((await h.repository.listTasks()).length, 1);
  assert.equal((await h.repository.openSession(s.session.id)).session.pendingTask, false);
  await h.repository.appendUserMessage(s.session.id, message(5, 'user', '再记一项'));
  await h.repository.completeTurn(s.session.id, 5, message(6, 'assistant', '确认'), true, 2, true);
  await h.repository.cancelDemoTask(s.session.id, message(7, 'assistant', '取消'));
  assert.equal((await h.repository.listTasks()).length, 1);
  h.db.close();
});

test('restoring examples leaves personal tasks and saved conversations intact', async () => {
  const h = await harness();
  await h.repository.addTask(task('personal'));
  const s = await session(h);
  await h.repository.restoreExampleTasks([task()]);
  assert.equal((await h.repository.listTasks()).length, 2);
  assert.equal((await h.repository.openSession(s.session.id)).messages.length, 1);
  h.db.close();
});

test('concurrent repository operations are serialized instead of nesting transactions', async () => {
  const h = await harness([]);
  await Promise.all(Array.from({ length: 10 }, (_, index) => h.repository.createSession('demo', '', [])));
  assert.equal((await h.repository.listSessions()).length, 10);
  h.db.close();
});

test('creating a session does not query an uncommitted insert on the native read connection', async () => {
  const h = await harness([]);
  const originalQuery = h.port.query.bind(h.port);
  h.port.query = async (sql, args) => {
    if (sql.startsWith('SELECT s.*')) throw new Error('Uncommitted row is not visible to native reader');
    return originalQuery(sql, args);
  };
  const created = await session(h);
  assert.equal(created.messages[0].status, 'complete');
  assert.equal(h.db.prepare('SELECT COUNT(*) AS n FROM sessions').get().n, 1);
  h.db.close();
});

test('newer schema is rejected without deleting any data', async () => {
  const h = await harness();
  h.db.exec('PRAGMA user_version = 99');
  await assert.rejects(h.repository.initialize([]));
  assert.equal((await h.repository.listTasks()).length, 1);
  h.db.close();
});

test('empty startup session survives database reopen, while an interrupted user turn prevents reuse', async () => {
  const directory = await mkdtemp(join(tmpdir(), 'studyhelper-empty-session-'));
  let db = new DatabaseSync(join(directory, 'studyhelper.db'));
  try {
    let repository = new StudyRepository(adapter(db));
    await repository.initialize([]);
    const empty = await repository.createSession('cloud', 'same-model', [message(1, 'assistant', '欢迎')]);
    db.close(); db = new DatabaseSync(join(directory, 'studyhelper.db'));
    repository = new StudyRepository(adapter(db)); await repository.initialize([]);
    assert.equal((await repository.readReusableStartupSession('cloud', 'same-model')).session.id, empty.session.id);
    assert.equal((await repository.listSessions()).length, 1);
    await repository.appendUserMessage(empty.session.id, message(2, 'user', '未完成的请求'));
    db.close(); db = new DatabaseSync(join(directory, 'studyhelper.db'));
    repository = new StudyRepository(adapter(db)); await repository.initialize([]);
    assert.equal(await repository.readReusableStartupSession('cloud', 'same-model'), undefined);
    assert.equal((await repository.openSession(empty.session.id)).messages[1].status, 'interrupted');
  } finally {
    if (db.isOpen) db.close();
    await rm(directory, { recursive: true, force: true });
  }
});

test('disk close/reopen restores messages, task edits, pending card and active session', async () => {
  const directory = await mkdtemp(join(tmpdir(), 'studyhelper-rdb-test-'));
  try {
    let db = new DatabaseSync(join(directory, 'studyhelper.db'));
    let repository = new StudyRepository(adapter(db));
    await repository.initialize([task()]);
    const s = await repository.createSession('demo', '', [message(1, 'assistant', '欢迎')]);
    await repository.appendUserMessage(s.session.id, message(2, 'user', '作业'));
    await repository.completeTurn(s.session.id, 2, message(3, 'assistant', '确认'), true, 2, true);
    const value = task();
    value.done = true; value.status = 'completed'; value.score = 88;
    await repository.updateTask(value);
    db.close();
    db = new DatabaseSync(join(directory, 'studyhelper.db'));
    repository = new StudyRepository(adapter(db));
    await repository.initialize([task()]);
    assert.equal(await repository.getActiveSessionId(), s.session.id);
    const loaded = await repository.openSession(s.session.id);
    assert.equal(loaded.session.pendingTask, true);
    assert.equal(loaded.session.taskStage, 2);
    assert.equal(loaded.messages.length, 3);
    assert.equal((await repository.listTasks())[0].done, true);
    db.close();
  } finally {
    await rm(directory, { recursive: true, force: true });
  }
});

test('updating a deleted task fails rather than reporting a successful phantom update', async () => {
  const h = await harness();
  await h.repository.deleteTask('one');
  await assert.rejects(h.repository.updateTask(task()), /no longer exists/);
  assert.deepEqual(await h.repository.listTasks(), []);
  h.db.close();
});

test('cancelling a non-pending or deleted session cannot insert an orphan confirmation', async () => {
  const h = await harness();
  const s = await session(h);
  await assert.rejects(h.repository.cancelDemoTask(s.session.id, message(2, 'assistant', '取消')), /No pending/);
  await h.repository.deleteSession(s.session.id);
  await assert.rejects(h.repository.cancelDemoTask(s.session.id, message(2, 'assistant', '取消')), /no longer exists/);
  assert.equal(h.db.prepare('SELECT COUNT(*) AS n FROM messages').get().n, 0);
  h.db.close();
});

test('restored model context excludes greetings, errors, interrupted and unanswered requests', () => {
  const messages = [
    { ...message(1, 'assistant', '欢迎'), status: 'complete' },
    { ...message(2, 'user', '问题'), status: 'answered' },
    { ...message(3, 'assistant', '回答'), status: 'complete' },
    { ...message(4, 'user', '失败问题'), status: 'failed' },
    { ...message(5, 'error', '超时'), status: 'failed' },
    { ...message(6, 'user', '中断问题'), status: 'interrupted' }
  ];
  assert.deepEqual(createRestoredContext(messages), [
    { role: 'user', content: '问题' }, { role: 'assistant', content: '回答' }
  ]);
});

for (const learningMode of ['deep','exam']) {
 test(`untouched ${learningMode} session survives disk reopen with its mode and group intact`, async () => {
  const directory=await mkdtemp(join(tmpdir(),'studyhelper-unused-learning-'));
  const path=join(directory,'studyhelper.db');let db=new DatabaseSync(path);
  try {
   let repository=new StudyRepository(adapter(db));await repository.initialize([]);
   const regular=await repository.createSession('cloud','model',[message(1,'assistant','欢迎')]);
   const lesson=await repository.createSession('cloud','model',[message(1,'assistant','学习欢迎')],true,regular.session.id,learningMode);
   db.close();db=new DatabaseSync(path);repository=new StudyRepository(adapter(db));await repository.initialize([]);
   const restored=await repository.readReusableStartupSession('cloud','model');
   assert.equal(restored.session.id,lesson.session.id);assert.equal(restored.session.chatMode,learningMode);
   assert.equal(await repository.readChatModePartner(lesson.session.id,'regular'),regular.session.id);
   assert.equal((await repository.listSessions()).length,2);
  } finally {if(db.isOpen)db.close();await rm(directory,{recursive:true,force:true});}
 });
}

test('startup fallback ignores other connections and pending tasks and prioritizes active unused chat',async()=>{
 const h=await harness([]);
 try {
  const first=await h.repository.createSession('cloud','current',[message(1,'assistant','欢迎')]);
  await h.repository.createSession('cloud','other',[message(1,'assistant','其他模型')]);
  await h.repository.createSession('demo','',[message(1,'assistant','模拟')]);
  const pending=await h.repository.createSession('cloud','current',[message(1,'assistant','待确认')]);
  h.db.prepare('UPDATE sessions SET pending_task=1 WHERE id=?').run(pending.session.id);
  const restored=await h.repository.readReusableStartupSession('cloud','current');
  assert.equal(restored.session.id,first.session.id);
  assert.equal(await h.repository.getActiveSessionId(),first.session.id);
  const newer=await h.repository.createSession('cloud','current',[message(1,'assistant','较新的欢迎')]);
  h.db.prepare('UPDATE sessions SET updated_at=updated_at+10000 WHERE id=?').run(newer.session.id);
  await h.repository.openSession(first.session.id);
  assert.equal((await h.repository.readReusableStartupSession('cloud','current')).session.id,first.session.id);
 } finally {h.db.close();}
});
