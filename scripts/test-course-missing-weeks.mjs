import assert from 'node:assert/strict';
import test from 'node:test';
import { DatabaseSync } from 'node:sqlite';
import { api, sampleSnapshot, sampleCandidate, scriptedModel, call, toolResponse, testConfig } from './course-agent-test-api.mjs';

function missing() {
  const snapshot = sampleSnapshot(), candidate = sampleCandidate();
  snapshot.regions[0].blocks.at(-1).text = '线性代数 教师：陈老师 教室：A101';
  candidate.entries[0].weeks = '';
  candidate.entries[0].weeksEvidence = [];
  return { snapshot, candidate };
}
const ids = snapshot => snapshot.regions.flatMap(r => r.blocks.map(b => b.id));
const validate = ({ snapshot, candidate }) => api.validateCourseCandidate(JSON.stringify(candidate), snapshot, ids(snapshot));

test('missing weeks produce pending preview, never guessed default weeks', () => {
  const result = validate(missing());
  assert.equal(result.ok, true, result.errors.join(';'));
  assert.deepEqual(result.draft.entries[0].weeks, []);
  assert.equal(result.draft.entries[0].weeksText, '');
  assert.match(result.draft.warnings.join(';'), /选择适用起止周/);
});
test('inventing weeks on a weekless source remains rejected', () => {
  const fixture = missing();
  fixture.candidate.entries[0].weeks = '1-16周';
  fixture.candidate.entries[0].weeksEvidence = ['course-1'];
  assert.equal(validate(fixture).ok, false);
});
for (const text of ['1-16周', '1-16周(单)', '1-16(单)周', '单周', '周次：1-16']) {
  test('cannot erase existing week information: ' + text, () => {
    const fixture = missing();
    fixture.snapshot.regions[0].blocks.at(-1).text += ' ' + text;
    assert.equal(validate(fixture).ok, false);
  });
}
test('weekly recurrence without a numbered week range still needs the user range', () => {
  const fixture=missing();
  fixture.snapshot.regions[0].blocks[2].text+=' 每周';
  assert.equal(validate(fixture).ok,true);
});
test('global week legend cannot be bypassed with an empty week value', () => {
  const fixture = missing();
  fixture.snapshot.regions[0].blocks.push({ ...fixture.snapshot.regions[0].blocks[0], id:'legend', kind:'context', text:'全部课程 1-18周' });
  assert.equal(validate(fixture).ok, false);
});
test('unread evidence, partial pages and malformed missing evidence remain rejected', () => {
  const fixture = missing();
  assert.equal(api.validateCourseCandidate(JSON.stringify(fixture.candidate), fixture.snapshot, ['h-day','h-section']).ok, false);
  fixture.snapshot.coverage = 'partial';
  assert.equal(validate(fixture).ok, false);
  fixture.snapshot.coverage = 'complete';
  fixture.candidate.entries[0].weeksEvidence = ['course-1'];
  assert.equal(validate(fixture).ok, false);
});
test('user range applies only to missing courses and leaves original draft untouched', () => {
  const fixture = missing();
  const second = structuredClone(fixture.candidate.entries[0]);
  Object.assign(second, {title:'算法设计', weekday:'2', weekdayEvidence:['h-tuesday'], weeks:'2-8周(双)', titleEvidence:['course-2'], weeksEvidence:['course-2']});
  fixture.snapshot.regions[0].blocks.push({...fixture.snapshot.regions[0].blocks[0],id:'h-tuesday',column:2,text:'星期二'});
  fixture.snapshot.regions[0].blocks.push({...fixture.snapshot.regions[0].blocks[2],id:'course-2',column:2,text:'算法设计 2-8周(双) 教师：陈老师 教室：A101'});
  fixture.candidate.entries.push(second);
  fixture.candidate.accountedBlockIds.push('course-2');
  const pending = validate(fixture);
  assert.equal(pending.ok, true, pending.errors.join(';'));
  const resolved = api.resolveMissingCourseWeeks(pending.draft, 3, 5);
  assert.deepEqual(resolved.entries[0].weeks, [3,4,5]);
  assert.deepEqual(resolved.entries[1].weeks, [2,4,6,8]);
  assert.equal(resolved.entries[1].weeksText, '2-8周(双)');
  assert.deepEqual(pending.draft.entries[0].weeks, []);
  assert.match(resolved.warnings.join(';'), /由你指定/);
});
test('numeric weeks under a week column header cannot be erased', () => {
  const fixture = missing();
  fixture.snapshot.regions[0].blocks[0].text='星期';
  fixture.snapshot.regions[0].blocks[2].text+=' 星期三 第1-2节';
  fixture.candidate.entries[0].weekdayEvidence=['course-1'];
  fixture.snapshot.regions[0].blocks.push({...fixture.snapshot.regions[0].blocks[0],id:'week-heading',column:2,text:'周次'});
  fixture.snapshot.regions[0].blocks.push({...fixture.snapshot.regions[0].blocks[2],id:'week-value',column:2,text:'1-16'});
  fixture.candidate.accountedBlockIds.push('week-value');
  assert.equal(validate(fixture).ok,false);
});
test('user-chosen weeks recompute overlap warnings', () => {
  const pending=validate(missing()).draft;
  pending.entries.push({...pending.entries[0],id:'second',title:'算法设计'});
  const resolved=api.resolveMissingCourseWeeks(pending,1,16);
  assert.match(resolved.warnings.join(';'),/重叠安排/);
});
test('invalid user ranges and malformed non-empty week values cannot be repaired silently', () => {
  const pending = validate(missing()).draft;
  for (const [first,last] of [[0,16],[1,61],[8,3],[1.5,16],[NaN,16]]) {
    assert.throws(() => api.resolveMissingCourseWeeks(pending, first, last));
  }
  const envelope = {version:1, requestId:'test', system:'qiangzhi', origin:'https://school.invalid', ok:true, error:'', academicTerm:'', entries:[{
    title:'数学',teacher:'',location:'',weekday:'1',sections:'1-2',weeks:'坏周次',startTime:'',endTime:''}]};
  assert.equal(api.parseCourseImport(JSON.stringify(envelope),'test','qiangzhi','https://school.invalid',true).errors.length,1);
  envelope.entries[0].weeks='';
  assert.equal(api.parseCourseImport(JSON.stringify(envelope),'test','qiangzhi','https://school.invalid').errors.length,1);
  assert.equal(api.parseCourseImport(JSON.stringify(envelope),'test','qiangzhi','https://school.invalid',true).errors.length,0);
});
test('SQLite refuses unresolved drafts, preserves old schedule, then saves and reloads chosen weeks', async () => {
  const db = new DatabaseSync(':memory:');
  const repo = new api.StudyRepository({async execute(sql,args){db.prepare(sql).run(...args)},async query(sql,args){return db.prepare(sql).all(...args)},
    async begin(){db.exec('BEGIN')},async commit(){db.exec('COMMIT')},async rollback(){db.exec('ROLLBACK')}});
  try {
    await repo.initialize([]);
    const original = api.validateCourseCandidate(JSON.stringify(sampleCandidate()),sampleSnapshot(),ids(sampleSnapshot())).draft;
    const saved = await repo.replaceSchedule(original,'2026-09-07');
    const pending = validate(missing()).draft;
    await assert.rejects(repo.replaceSchedule(pending,'2026-09-07'));
    assert.deepEqual(await repo.readSchedule(), saved);
    const chosen = api.resolveMissingCourseWeeks(pending, 3, 5);
    await repo.replaceSchedule(chosen,'2026-09-07');
    const loaded = await repo.readSchedule();
    assert.deepEqual(loaded.entries[0].weeks,[3,4,5]);
    assert.equal(api.courseViewForDate(loaded.entries,loaded.startDate,'2026-09-16').length,0);
    assert.equal(api.courseViewForDate(loaded.entries,loaded.startDate,'2026-09-23').length,1);
    assert.equal(api.courseViewForDate(loaded.entries,loaded.startDate,'2026-10-14').length,0);
  } finally {db.close();}
});
test('production agent can submit a weekless candidate after inspect without guessing', async () => {
  const fixture = missing();
  const model = scriptedModel((_body,step) => toolResponse(step===1 ? call('inspect_locked_page',{},'inspect') : call('validate_schedule_candidate',fixture.candidate,'submit')));
  const outcome = await new api.CourseAgentService(model.service).recognize(testConfig(),fixture.snapshot,()=>{});
  assert.equal(outcome.status,'success');
  assert.deepEqual(outcome.draft.entries[0].weeks,[]);
  assert.equal(model.requests.length,2);
});
