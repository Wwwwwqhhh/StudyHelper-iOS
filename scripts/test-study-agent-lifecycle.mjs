import assert from 'node:assert/strict';
import test from 'node:test';
import { api, testConfig, call, toolResponse } from './course-agent-test-api.mjs';
import { runGraph } from '../tools/agent-runtime/src/graph.mjs';
const tick=()=>new Promise(resolve=>setImmediate(resolve));
const text=value=>({statusCode:200,body:JSON.stringify({choices:[{message:{role:'assistant',content:value},finish_reason:'stop'}]})});
function harness(script,source=()=>undefined,loader=async()=>({runGraph})) {
  const sent=[];let cancelled=0;
  const service=new api.OpenAIChatService({async send(request){sent.push(JSON.parse(request.body));return script(sent.at(-1),sent.length)},cancel(){cancelled++}}, {getKey(){return 'anonymous-test-key'}});
  return { conversation:new api.AIConversation(service,source,loader),sent,get cancelled(){return cancelled} };
}

test('formal conversation uses LangGraph to combine existing schedule and homework readers',async()=>{
  const reads=[];let loads=0;
  const source={async readSchedule(){reads.push('schedule');return {startDate:'2026-11-02',academicTerm:'秋',entries:[{id:'c1',title:'匿名数学',location:'A101',weekday:1,startSection:1,endSection:2,weeks:[1],weeksText:'1周',startTime:'08:00',endTime:'09:35'}]}},
    async readCourseTimetable(){return {periods:[]}},async listTasks(){reads.push('homework');return [{id:'h1',title:'匿名作业',course:'数学',deadline:'下次课前',done:false}]}};
  const h=harness((request,round)=>{
    if(round===1){assert.ok(request.messages[0].content.includes('当前日期'));assert.ok(request.tools.some(t=>t.function.name==='query_schedule'));return toolResponse(call('query_schedule',{fromDate:'2026-11-02',toDate:'2026-11-02'},'schedule-call'))}
    if(round===2){assert.ok(request.messages.some(m=>m.role==='tool'&&m.tool_call_id==='schedule-call'&&m.content.includes('匿名数学')));return toolResponse(call('query_homework',{done:'pending',course:''},'homework-call'))}
    assert.ok(request.messages.some(m=>m.role==='tool'&&m.tool_call_id==='homework-call'&&m.content.includes('匿名作业')));
    return text('有匿名数学课，还有匿名作业。');
  },()=>source,async()=>{loads++;return {runGraph}});
  const result=await h.conversation.send(testConfig(),'明天有什么课，还有哪些未完成作业？','','session-a');
  assert.equal(result.status,'success');assert.deepEqual(reads,['schedule','homework']);assert.equal(loads,1);assert.equal(h.sent.length,3);
  assert.equal(h.conversation.isBusy(),false);
});
test('reset before native graph loading finishes prevents model calls and releases busy state',async()=>{
  let release;const loading=new Promise(resolve=>{release=resolve});
  const h=harness(()=>{throw Error('must not call model')},()=>undefined,()=>loading);
  const pending=h.conversation.send(testConfig(),'旧问题','','old-session');
  assert.equal(h.conversation.isBusy(),true);h.conversation.reset();release({runGraph});
  assert.equal((await pending).status,'cancelled');assert.equal(h.sent.length,0);assert.equal(h.conversation.isBusy(),false);
});
test('cancelled in-flight response cannot execute a subsequent business tool',async()=>{
  let release;let reads=0;
  const h=harness(()=>new Promise(resolve=>{release=resolve}),()=>{reads++;throw Error('must not read')});
  const old=h.conversation.send(testConfig(),'查询作业','','old-session');await tick();
  h.conversation.reset();release(toolResponse(call('query_homework',{done:'all',course:''})));
  assert.equal((await old).status,'cancelled');assert.equal(reads,0);assert.equal(h.conversation.isBusy(),false);
});
test('tool calling disabled still uses graph for ordinary chat without reading local data',async()=>{
  const config=testConfig();config.profiles[0].supportsToolCalling=false;let loads=0;
  const h=harness(request=>{assert.equal(request.tools,undefined);return text('普通问答')},()=>{throw Error('must not read')},async()=>{loads++;return {runGraph}});
  assert.equal((await h.conversation.send(config,'解释牛顿定律','','session')).text,'普通问答');assert.equal(loads,1);
});
test('existing import request becomes graph waiting action while preserving confirmation card contract',async()=>{
  const h=harness((_,round)=>round===1?toolResponse(call('open_course_import',{},'import-1')):text('后续回答'));
  const result=await h.conversation.send(testConfig(),'导入课表','','session');
  assert.equal(result.status,'tools');assert.equal(result.toolCalls[0].id,'import-1');assert.equal(h.conversation.isBusy(),false);
  await h.conversation.send(testConfig(),'解释导数','','session');
  assert.equal(h.sent[1].messages.some(m=>m.tool_calls||m.role==='tool'),false);
});
test('native graph loading failure never falls back to the previous model-only execution path',async()=>{
  const h=harness(()=>{throw Error('must not request')},()=>undefined,async()=>{throw Error('private loader details')});
  const result=await h.conversation.send(testConfig(),'问题','','session');
  assert.equal(result.status,'error');assert.ok(!result.text.includes('private loader'));assert.equal(h.sent.length,0);assert.equal(h.conversation.isBusy(),false);
});
test('mismatched graph run/session result is rejected',async()=>{
  const loader=async()=>({async runGraph(){return JSON.stringify({runId:'other',sessionId:'other-session',status:'completed',text:'错误会话回答',actionJson:'',errorCode:'',modelCalls:0,toolCalls:0})}});
  const h=harness(()=>text('unused'),()=>undefined,loader);
  const result=await h.conversation.send(testConfig(),'问题','','session');
  assert.equal(result.status,'error');assert.ok(!result.text.includes('错误会话回答'));
});
test('configuration is fixed before asynchronous native graph loading',async()=>{
  let release;const loading=new Promise(resolve=>{release=resolve});const config=testConfig();
  const h=harness(request=>{assert.equal(request.model,'fixture-tools');return text('原连接回答')},()=>undefined,()=>loading);
  const pending=h.conversation.send(config,'问题','','session');config.profiles[0].model='changed-after-send';
  release({runGraph});assert.equal((await pending).text,'原连接回答');
});

test('natural-language homework request hands off through a real model-selected tool',async()=>{
 const h=harness(request=>{
   assert.ok(request.tools.some(t=>t.function.name==='open_homework_sync'));
   return toolResponse(call('open_homework_sync',{},'homework-call'));
 });
 const result=await h.conversation.send(testConfig(),'把编译原理老师布置的任务更新一下，再告诉我哪些没交','','session');
 assert.equal(result.status,'tools');assert.equal(result.toolCalls[0].function.name,'open_homework_sync');
 assert.equal(result.toolCalls[0].function.arguments,'{}');assert.equal(h.conversation.isBusy(),false);
});
