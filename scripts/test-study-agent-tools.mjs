import assert from 'node:assert/strict';
import test from 'node:test';
import { DatabaseSync } from 'node:sqlite';
import { api } from './course-agent-test-api.mjs';

async function fixture() {
  const db = new DatabaseSync(':memory:');
  const repo = new api.StudyRepository({
    async execute(sql,args){db.prepare(sql).run(...args)},async query(sql,args){return db.prepare(sql).all(...args)},
    async begin(){db.exec('BEGIN')},async commit(){db.exec('COMMIT')},async rollback(){db.exec('ROLLBACK')}
  });
  await repo.initialize([]);
  const tools = new api.StudyQueryTools(()=>repo);
  return { db, repo, tools, execute:async(name,args)=>JSON.parse(await tools.execute(name,JSON.stringify(args),'query-1')) };
}
const entry = {id:'anonymous-course',title:'匿名数学',teacher:'匿名教师',location:'A101',weekday:1,
  startSection:1,endSection:2,weeks:[1,3],weeksText:'1-3周(单)',startTime:'',endTime:''};
const schedule = {system:'ai_generic',origin:'https://school.invalid',academicTerm:'2026秋',entries:[entry],errors:[],warnings:[],duplicateCount:0};

test('query tools and extensible registry exist',()=>{
  assert.equal(typeof api.StudyQueryTools,'function');assert.equal(typeof api.AgentToolRegistry,'function');
});
test('schedule distinguishes not imported, no class, odd weeks and dates before term',async()=>{
  const f=await fixture();try {
    const missing=await f.execute('query_schedule',{fromDate:'2026-09-07',toDate:'2026-09-07'});
    assert.equal(missing.status,'empty');assert.equal(missing.data.imported,false);
    await f.repo.replaceSchedule(schedule,'2026-09-07');
    const result=await f.execute('query_schedule',{fromDate:'2026-09-06',toDate:'2026-09-21'});
    assert.equal(result.status,'ok');assert.equal(result.data.imported,true);
    assert.equal(result.data.days[0].teachingWeek,0);
    assert.equal(result.data.days.find(day=>day.date==='2026-09-07').weekday,'周一');
    assert.equal((await f.execute('query_schedule',{fromDate:'2026-11-03',toDate:'2026-11-03'})).data.days[0].weekday,'周二');
    assert.deepEqual(result.data.days.filter(day=>day.courses.length).map(day=>day.date),['2026-09-07','2026-09-21']);
    assert.equal(result.data.days[1].courses[0].title,'匿名数学');
    assert.ok(result.data.days[1].courses[0].start.includes(':'));
    assert.equal((await f.execute('query_schedule',{fromDate:'2026-09-14',toDate:'2026-09-14'})).status,'empty');
  } finally {f.db.close()}
});
for(const args of [null,[],{}, {fromDate:'2026-02-30',toDate:'2026-03-01'},
  {fromDate:'2026-09-02',toDate:'2026-09-01'}, {fromDate:'2026-09-01',toDate:'2026-10-02'},
  {fromDate:'2026-09-01',toDate:'2026-09-01',extra:'ignore'}]) {
  test('invalid schedule interval rejected before storage access '+JSON.stringify(args),async()=>{
    let reads=0;const tools=new api.StudyQueryTools(()=>{reads++;throw Error('storage must not be accessed')});
    const result=JSON.parse(await tools.execute('query_schedule',JSON.stringify(args),'q'));
    assert.equal(result.status,'error');assert.equal(reads,0);
  });
}
test('homework reads repository, filters done/course and preserves free text deadline',async()=>{
  const f=await fixture();try {
    await f.repo.addTask({id:'task-a',title:'匿名练习',course:'数学',deadline:'下周课前',done:false});
    await f.repo.addTask({id:'task-b',title:'匿名阅读',course:'英语',deadline:'待老师通知',done:true,score:88});
    const pending=await f.execute('query_homework',{done:'pending',course:''});
    assert.deepEqual(pending.data.tasks.map(t=>t.id),['task-a']);assert.equal(pending.data.tasks[0].deadline,'下周课前');
    assert.deepEqual((await f.execute('query_homework',{done:'completed',course:'英语'})).data.tasks.map(t=>t.id),['task-b']);
    assert.equal((await f.execute('query_homework',{done:'all',course:'不存在'})).status,'empty');
    assert.equal((await f.execute('query_homework',{done:'tomorrow',course:''})).status,'error');
    assert.equal((await f.repo.listTasks()).length,2);
  }finally{f.db.close()}
});
test('storage errors are explicit and never replaced with demo data',async()=>{
  const tools=new api.StudyQueryTools(()=>{throw Error('private storage failure')});
  const result=JSON.parse(await tools.execute('query_homework','{"done":"all","course":""}','q'));
  assert.equal(result.status,'error');assert.ok(!JSON.stringify(result).includes('private storage failure'));
});
test('registry can add a tool without changing graph and rejects unknown dispatch',async()=>{
  const registry=new api.AgentToolRegistry();
  const definition={type:'function',function:{name:'extra_read',description:'anonymous',parameters:{type:'object',properties:{},required:[],additionalProperties:false}}};
  registry.register(definition,{async execute(){return '{"status":"ok","data":"extra","message":"","actionId":""}'}});
  assert.equal(registry.definitions()[0].function.name,'extra_read');
  assert.equal(JSON.parse(await registry.execute('extra_read','{}','q')).data,'extra');
  assert.equal(JSON.parse(await registry.execute('missing','{}','q')).status,'error');
  assert.throws(()=>registry.register(definition,{async execute(){return '{}'}}));
});
test('graph conversation combines two actual SQLite-backed business tools',async()=>{
  const f=await fixture();try {
    await f.repo.replaceSchedule(schedule,'2026-09-07');
    await f.repo.addTask({id:'sqlite-homework',title:'匿名数据库作业',course:'数学',deadline:'下次课前',done:false});
    let round=0;
    const config={schemaVersion:1,activeProfile:'t',connectTimeoutMs:1200,readTimeoutMs:30000,profiles:[{id:'t',displayName:'测试',provider:'测试',protocol:'openai-chat-completions',baseUrl:'https://example.com/v1',model:'fixture',credentialId:'fixture',supportsAudioInput:false,supportsToolCalling:true}]};
    const service=new api.OpenAIChatService({cancel(){},async send(request){
      const messages=JSON.parse(request.body).messages;
      if(++round<=2){const name=round===1?'query_schedule':'query_homework';const args=round===1?{fromDate:'2026-09-07',toDate:'2026-09-07'}:{done:'pending',course:''};
        return {statusCode:200,body:JSON.stringify({choices:[{message:{content:null,tool_calls:[{id:'call-'+round,type:'function',function:{name,arguments:JSON.stringify(args)}}]},finish_reason:'tool_calls'}]})}}
      const results=messages.filter(m=>m.role==='tool').map(m=>JSON.parse(m.content));
      assert.equal(results[0].data.days[0].courses[0].title,'匿名数学');assert.equal(results[1].data.tasks[0].title,'匿名数据库作业');
      return {statusCode:200,body:JSON.stringify({choices:[{message:{content:'匿名数学和匿名数据库作业'},finish_reason:'stop'}]})};
    }},{getKey(){return 'anonymous-fixture'}});
    const outcome=await new api.AIConversation(service,()=>f.repo).send(config,'组合查询','','sqlite-session');
    assert.equal(outcome.status,'success');assert.equal(round,3);assert.equal((await f.repo.listTasks()).length,1);
  }finally{f.db.close()}
});
