import assert from 'node:assert/strict';
import test from 'node:test';
import { DatabaseSync } from 'node:sqlite';
import { api, testConfig, call, toolResponse, scriptedModel, sampleSnapshot, sampleCandidate } from './course-agent-test-api.mjs';

const allIds = snap => snap.regions.flatMap(region => region.blocks.map(block => block.id));

test('nullable-content real protocol tool request produces an actual navigation proposal', async () => {
  const h = scriptedModel(() => toolResponse(call('open_course_import', {})));
  const result = await new api.AIConversation(h.service).send(testConfig(), '帮我把教务里的课表导入', '');
  assert.equal(result.status, 'tools');
  assert.equal(result.toolCalls[0].function.name, 'open_course_import');
  assert.equal(h.requests[0].tools[0].function.name, 'open_course_import');
});
for(const toolCalls of [null,[]])test('ordinary text remains usable with empty tool_calls '+JSON.stringify(toolCalls),async()=>{
  const h=scriptedModel(()=>({statusCode:200,body:JSON.stringify({choices:[{message:{role:'assistant',content:'2',tool_calls:toolCalls},finish_reason:'stop'}]})}));
  const result=await h.service.complete(testConfig(),[{role:'user',content:'1+1'}],api.courseNavigationTools());
  assert.equal(result.status,'success');assert.equal(result.text,'2');
});
for (const [name, response] of [
  ['unknown tool', toolResponse(call('execute_script', { script: 'alert(1)' }))],
  ['truncated tool', toolResponse(call('inspect_locked_page', {}), 'length')],
  ['duplicate tool batch', { statusCode: 200, body: JSON.stringify({choices:[{message:{content:null,
    tool_calls:[call('inspect_locked_page',{}),call('inspect_locked_page',{},'2')]}}]}) }]
]) test('reject ' + name, async () => {
  const result = await scriptedModel(() => response).service.complete(testConfig(), [], api.courseExtractionTools());
  assert.equal(result.status, 'error');
});

test('valid candidate survives production SQLite save/read and natural-week display', async () => {
  const snap = sampleSnapshot();
  const result = api.validateCourseCandidate(JSON.stringify(sampleCandidate()), snap, allIds(snap));
  assert.equal(result.ok, true, result.errors.join(';'));
  const db = new DatabaseSync(':memory:');
  const repo = new api.StudyRepository({ async execute(sql,args){db.prepare(sql).run(...args)},
    async query(sql,args){return db.prepare(sql).all(...args)}, async begin(){db.exec('BEGIN')},
    async commit(){db.exec('COMMIT')}, async rollback(){db.exec('ROLLBACK')} });
  await repo.initialize([]);
  const saved = await repo.replaceSchedule(result.draft, '2026-09-09', {id:'commit-1',expectedImportId:'',actionId:''});
  const read = await repo.readSchedule();
  assert.deepEqual(read, saved);
  assert.equal(read.system, 'ai_generic');
  assert.equal(api.courseViewForDate(read.entries, read.startDate, '2026-09-09')[0].title, '线性代数');
  assert.equal(api.courseViewForDate(read.entries, read.startDate, '2026-09-16').length, 1);
  assert.equal(await repo.readCourseImportReceipt('commit-1'), saved.importId);
  db.close();
});
for (const [name, mutate] of [
  ['invented title', c => { c.entries[0].title = '凭空新增的课程' }],
  ['invented weekday', c => { c.entries[0].weekday = '5' }],
  ['invented section', c => { c.entries[0].sections = '5-6' }],
  ['invented weeks', c => { c.entries[0].weeks = '1-18周' }],
  ['missing weeks', c => { c.entries[0].weeks = '' }],
  ['unknown evidence', c => { c.entries[0].titleEvidence = ['another-task'] }],
  ['omitted course block', c => { c.accountedBlockIds = [] }],
  ['wrong source type', c => { c.entries[0].weekday = 3 }],
  ['invalid optional field', c => { c.entries[0].location = 'a'.repeat(301) }],
  ['empty courses', c => { c.entries = [] }]
]) test('candidate must reject ' + name, () => {
  const snap = sampleSnapshot(), candidate = sampleCandidate(); mutate(candidate);
  assert.equal(api.validateCourseCandidate(JSON.stringify(candidate), snap, allIds(snap)).ok, false);
});
for (const coverage of ['partial','unknown']) test('reject insufficient snapshot coverage ' + coverage, () => {
  const snap = sampleSnapshot(); snap.coverage = coverage;
  assert.equal(api.validateCourseCandidate(JSON.stringify(sampleCandidate()), snap, allIds(snap)).ok, false);
});
test('reject unread evidence and stale/invalid snapshots', () => {
  const snap = sampleSnapshot();
  assert.equal(api.validateCourseCandidate(JSON.stringify(sampleCandidate()), snap, []).ok, false);
  assert.throws(() => api.parseCoursePageSnapshot(JSON.stringify(snap), 'another-read', snap.origin));
  snap.regions[0].blocks[0].x = null;
  assert.throws(() => api.parseCoursePageSnapshot(JSON.stringify(snap), snap.requestId, snap.origin));
});

test('real service tool loop reads, rejects an invented field, corrects against evidence and returns preview', async () => {
  const snap = sampleSnapshot(), invalid = sampleCandidate(); invalid.entries[0].sections = '5-6';
  const steps = [call('inspect_locked_page',{},'1'),call('read_schedule_region',{regionId:'r0',cursor:0},'2'),
    call('validate_schedule_candidate',invalid,'3'),call('validate_schedule_candidate',sampleCandidate(),'4')];
  const h = scriptedModel((_request, n) => toolResponse(steps[n-1]));
  const result = await new api.CourseAgentService(h.service).recognize(testConfig(), snap, () => {});
  assert.equal(result.status, 'success', result.text);
  assert.equal(result.draft.entries[0].startSection, 1);
  const feedback = h.requests[3].messages.at(-1);
  assert.equal(feedback.role, 'tool'); assert.equal(feedback.tool_call_id, '3');
  assert.equal(JSON.parse(feedback.content).ok, false);
  assert.equal(h.requests[0].max_tokens,8192);
});
test('three invalid candidates stop with an error, never silently save a partial schedule', async () => {
  const invalid = sampleCandidate(); invalid.entries[0].weeks='1-18周';
  const h = scriptedModel((_request,n) => toolResponse(n===1?call('inspect_locked_page',{},'1'):
    n===2?call('read_schedule_region',{regionId:'r0',cursor:0},'2'):call('validate_schedule_candidate',invalid,String(n))));
  const result = await new api.CourseAgentService(h.service).recognize(testConfig(),sampleSnapshot(),()=>{});
  assert.equal(result.status,'error'); assert.equal(h.requests.length,5); assert.match(result.text,/未保存/);
});
test('unread region, illegal cursor and duplicate calls cannot yield a candidate', async () => {
  const h=scriptedModel(()=>toolResponse(call('read_schedule_region',{regionId:'secret',cursor:0},'same')));
  const result=await new api.CourseAgentService(h.service).recognize(testConfig(),sampleSnapshot(),()=>{});
  assert.equal(result.status,'error'); assert.equal(h.requests.length,2);
});
test('unsupported capability and incomplete page fail before any network call',async()=>{
  const h=scriptedModel(()=>{throw Error('must not request')});
  const config=testConfig();config.profiles[0].supportsToolCalling=false;
  assert.equal((await new api.CourseAgentService(h.service).recognize(config,sampleSnapshot(),()=>{})).status,'error');
  const snap=sampleSnapshot();snap.coverage='partial';
  assert.equal((await new api.CourseAgentService(h.service).recognize(testConfig(),snap,()=>{})).status,'error');
  assert.equal(h.requests.length,0);
});
test('cancel ignores a late model response',async()=>{
  let resolve;
  const service=new api.OpenAIChatService({send(){return new Promise(r=>{resolve=r})},cancel(){}},{getKey(){return 'test'}});
  const agent=new api.CourseAgentService(service), pending=agent.recognize(testConfig(),sampleSnapshot(),()=>{});
  await new Promise(done=>setImmediate(done));
  agent.cancel();resolve(toolResponse(call('inspect_locked_page',{})));
  assert.equal((await pending).status,'cancelled');
});

function databaseHarness() {
  const db=new DatabaseSync(':memory:');
  const port={failReceipt:false,async execute(sql,args){if(this.failReceipt&&sql.startsWith('INSERT INTO course_import_receipts'))throw Error('injected receipt failure');db.prepare(sql).run(...args)},
    async query(sql,args){return db.prepare(sql).all(...args)},async begin(){db.exec('BEGIN')},async commit(){db.exec('COMMIT')},async rollback(){db.exec('ROLLBACK')}};
  return{db,port,repo:new api.StudyRepository(port)};
}
test('one confirmation is idempotent and changed content/version cannot reuse it',async()=>{
  const h=databaseHarness();await h.repo.initialize([]);
  const snap=sampleSnapshot(),draft=api.validateCourseCandidate(JSON.stringify(sampleCandidate()),snap,allIds(snap)).draft;
  const commit={id:'one',expectedImportId:'',actionId:''};
  const first=await h.repo.replaceSchedule(draft,'2026-09-09',commit);
  const repeat=await h.repo.replaceSchedule(draft,'2026-09-09',commit);
  assert.equal(repeat.importId,first.importId);assert.equal(h.db.prepare('SELECT COUNT(*) n FROM course_import_receipts').get().n,1);
  await assert.rejects(()=>h.repo.replaceSchedule(draft,'2026-09-10',commit));
  await assert.rejects(()=>h.repo.replaceSchedule(draft,'2026-09-09',{...commit,id:'two'}));
  assert.equal((await h.repo.readSchedule()).importId,first.importId);h.db.close();
});
test('receipt write failure rolls back courses and keeps previous confirmed data',async()=>{
  const h=databaseHarness();await h.repo.initialize([]);
  const snap=sampleSnapshot(),draft=api.validateCourseCandidate(JSON.stringify(sampleCandidate()),snap,allIds(snap)).draft;
  const first=await h.repo.replaceSchedule(draft,'2026-09-09');h.port.failReceipt=true;
  await assert.rejects(()=>h.repo.replaceSchedule(draft,'2026-09-09',{id:'fail',expectedImportId:first.importId,actionId:''}));
  assert.deepEqual(await h.repo.readSchedule(),first);assert.equal(await h.repo.readCourseImportReceipt('fail'),'');h.db.close();
});
test('chat action opens once, saves atomically with the receipt, and survives restart as completed',async()=>{
  const h=databaseHarness();await h.repo.initialize([]);
  const convo=await h.repo.createSession('cloud','fixture-tools',[]);
  await h.repo.appendUserMessage(convo.session.id,{id:1,role:'user',text:'导入课表'});
  await h.repo.completeTurn(convo.session.id,1,{id:2,role:'assistant',text:'请确认',importActionId:'action-1',importCallId:'provider-call'},true,0,false);
  assert.equal((await h.repo.openSession(convo.session.id)).messages[1].importActionState,'pending');
  assert.equal(await h.repo.updateCourseImportAction('action-1','browsing','导入页已打开'),true);
  assert.equal(await h.repo.updateCourseImportAction('action-1','browsing','重复打开'),false);
  const snap=sampleSnapshot(),draft=api.validateCourseCandidate(JSON.stringify(sampleCandidate()),snap,allIds(snap)).draft;
  await h.repo.prepareCourseImportCommit('chat-commit');
  await h.repo.replaceSchedule(draft,'2026-09-09',{id:'chat-commit',expectedImportId:'',actionId:'action-1'});
  await h.repo.initialize([]);
  const messages=(await h.repo.openSession(convo.session.id)).messages;
  assert.equal(messages[1].importActionState,'saved');assert.match(messages[1].text,/已保存/);
  assert.equal(messages[1].importCallId,'provider-call');
  assert.equal(await h.repo.readPendingCourseImportCommit(),'chat-commit');
  assert.notEqual(await h.repo.readCourseImportReceipt('chat-commit'),'');
  await h.repo.acknowledgeCourseImportCommit('chat-commit');
  assert.equal(await h.repo.readPendingCourseImportCommit(),'');
  await h.repo.clearSchedule();assert.notEqual(await h.repo.readCourseImportReceipt('chat-commit'),'');
  h.db.close();
});
test('pending/browsing actions expire after restart and never regain write permission',async()=>{
  const h=databaseHarness();await h.repo.initialize([]);
  const convo=await h.repo.createSession('cloud','fixture-tools',[]);
  await h.repo.appendUserMessage(convo.session.id,{id:1,role:'user',text:'导入'});
  await h.repo.completeTurn(convo.session.id,1,{id:2,role:'assistant',text:'确认',importActionId:'action'},true,0,false);
  await h.repo.initialize([]);
  assert.equal((await h.repo.openSession(convo.session.id)).messages[1].importActionState,'interrupted');
  assert.equal(await h.repo.updateCourseImportAction('action','browsing','open'),false);h.db.close();
});
test('v2 migration creates actions/receipts and keeps existing schedule unchanged',async()=>{
  const h=databaseHarness();await h.repo.initialize([]);
  const snap=sampleSnapshot(),draft=api.validateCourseCandidate(JSON.stringify(sampleCandidate()),snap,allIds(snap)).draft;
  const saved=await h.repo.replaceSchedule(draft,'2026-09-09');
  h.db.exec('DROP TRIGGER homework_score_insert;DROP TRIGGER homework_score_update;ALTER TABLE tasks DROP COLUMN status;ALTER TABLE tasks DROP COLUMN published;ALTER TABLE tasks DROP COLUMN score;ALTER TABLE tasks DROP COLUMN source;ALTER TABLE tasks DROP COLUMN last_synced_at;DROP TABLE course_import_actions;DROP TABLE course_import_receipts;PRAGMA user_version=2');
  await h.repo.initialize([]);assert.equal(h.db.prepare('PRAGMA user_version').get().user_version,8);
  assert.deepEqual(await h.repo.readSchedule(),saved);h.db.close();
});
test('redundant course-text evidence does not invalidate genuine merged section headers',()=>{
  const snap=sampleSnapshot(),course=snap.regions[0].blocks.find(b=>b.id==='course-1');course.rowSpan=2;
  snap.regions[0].blocks.find(b=>b.id==='h-section').text='第1节';
  snap.regions[0].blocks.push({...snap.regions[0].blocks[1],id:'section-2',row:2,text:'第2节'});
  const candidate=sampleCandidate();candidate.entries[0].sectionsEvidence=['h-section','section-2','course-1'];
  assert.equal(api.validateCourseCandidate(JSON.stringify(candidate),snap,allIds(snap)).ok,true);
});
test('teacher/location cannot be invented and other-region headers cannot provide evidence',()=>{
  const snap=sampleSnapshot(),candidate=sampleCandidate();candidate.entries[0].teacher='不存在的老师';
  assert.equal(api.validateCourseCandidate(JSON.stringify(candidate),snap,allIds(snap)).ok,false);
  const other=sampleSnapshot();other.regions.push({id:'other',kind:'table',label:'无关表格',blocks:[{...other.regions[0].blocks[0],id:'other-day'}]});
  other.regions[0].blocks[0].text='星期一';const value=sampleCandidate();value.entries[0].weekdayEvidence=['other-day'];
  assert.equal(api.validateCourseCandidate(JSON.stringify(value),other,allIds(other)).ok,false);
});
test('an English course-name substring is never evidence for a weekday',()=>{
  const snap=sampleSnapshot();snap.regions[0].blocks[2].text='Monetary Economics 第1-2节 1-16周 教师：陈老师 教室：A101';
  const candidate=sampleCandidate();candidate.entries[0].title='Monetary Economics';candidate.entries[0].weekday='1';
  candidate.entries[0].weekdayEvidence=['course-1'];candidate.entries[0].sectionsEvidence=['course-1'];
  assert.equal(api.validateCourseCandidate(JSON.stringify(candidate),snap,allIds(snap)).ok,false);
  snap.regions[0].blocks[2].text+=' Monday';
  assert.equal(api.validateCourseCandidate(JSON.stringify(candidate),snap,allIds(snap)).ok,true);
});
test('an import failure is tied to its original chat action and cannot overwrite a completed result',async()=>{
  const h=databaseHarness();await h.repo.initialize([]);
  const convo=await h.repo.createSession('cloud','fixture-tools',[]);
  await h.repo.appendUserMessage(convo.session.id,{id:1,role:'user',text:'导入课表'});
  await h.repo.completeTurn(convo.session.id,1,{id:2,role:'assistant',text:'确认',importActionId:'issue-action'},true,0,false);
  await h.repo.updateCourseImportAction('issue-action','browsing','正在读取');
  await h.repo.recordCourseImportProgress('issue-action','识别缺少周次，未保存');
  assert.match((await h.repo.openSession(convo.session.id)).messages[1].text,/缺少周次/);
  await h.repo.updateCourseImportAction('issue-action','failed','缺少周次，旧课表保留');
  await h.repo.recordCourseImportProgress('issue-action','迟到进度');
  const message=(await h.repo.openSession(convo.session.id)).messages[1];
  assert.equal(message.importActionState,'failed');assert.match(message.text,/缺少周次/);h.db.close();
});
