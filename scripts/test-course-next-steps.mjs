import assert from 'node:assert/strict';
import test from 'node:test';
import { spawn, execFileSync } from 'node:child_process';
import { stripTypeScriptTypes } from 'node:module';
import { api, testConfig, call, toolResponse, scriptedModel, sampleSnapshot, sampleCandidate } from './course-agent-test-api.mjs';
import { runCourseGraph } from '../tools/agent-runtime/src/graph.mjs';
const text=value=>({statusCode:200,body:JSON.stringify({choices:[{message:{content:value},finish_reason:'stop'}]})});
const tick=()=>new Promise(resolve=>setImmediate(resolve));

for(const phrase of ['帮我导入课表','把教务里的课程同步进来','重新导入课表','识别课表'])test('explicit import: '+phrase,async()=>{
  const h=scriptedModel(()=>toolResponse(call('open_course_import',{})));
  const result=await new api.AIConversation(h.service).send(testConfig(),phrase,'');
  assert.equal(result.status,'tools');assert.equal(h.requests.length,1);
});
for(const phrase of ['先不要导入课表','别帮我导入课表','导入课表功能怎么实现','你能导入课表吗','今天有什么课？','解释线性代数'])test('no execution intent: '+phrase,async()=>{
  const h=scriptedModel(request=>{assert.ok(!request.tools.some(t=>t.function.name==='open_course_import'));return text('正常回答');});
  assert.equal((await new api.AIConversation(h.service).send(testConfig(),phrase,'')).text,'正常回答');
  assert.equal(h.requests.length,1);
});
test('only text triggers one forced request, a genuine tool call creates exactly one card',async()=>{
  const h=scriptedModel((request,n)=>{
    if(n===1)return text('请手动导入');
    assert.deepEqual(request.tool_choice,{type:'function',function:{name:'open_course_import'}});
    assert.equal(request.tools.length,1);return toolResponse(call('open_course_import',{},'real-call'));
  });
  const out=await new api.AIConversation(h.service).send(testConfig(),'导入课表','');
  assert.equal(out.status,'tools');assert.equal(out.toolCalls.length,1);assert.equal(out.toolCalls[0].id,'real-call');assert.equal(h.requests.length,2);
});
for(const [name,response] of [['text',text('不能导入')],['unknown',toolResponse(call('unknown',{}))],
  ['bad arguments',toolResponse(call('open_course_import',{write:true}))],['HTTP rejection',{statusCode:400,body:'private message'}]])
test('bounded no-import feedback: '+name,async()=>{
  const h=scriptedModel((_,n)=>n===1?text('普通文字'):response);
  const out=await new api.AIConversation(h.service).send(testConfig(),'导入课表','');
  assert.equal(out.status,'error');assert.match(out.text,/本次未发起导入/);assert.match(out.text,/手动导入/);
  assert.ok(!out.text.includes('private message'));assert.equal(h.requests.length,2);
});
test('switching session during forced request cannot create a stale card',async()=>{
  let release;
  const h=scriptedModel((_,n)=>n===1?text('文字'):new Promise(resolve=>{release=resolve}));
  const conversation=new api.AIConversation(h.service);
  const pending=conversation.send(testConfig(),'导入课表','','old');await tick();
  conversation.reset();release(toolResponse(call('open_course_import',{})));
  assert.equal((await pending).status,'cancelled');assert.equal(h.requests.length,2);
});

test('independent fixture server serves the no-weeks example',async()=>{
  const child=spawn(process.execPath,['scripts/course-import-fixture-server.mjs'],{cwd:new URL('..',import.meta.url),env:{...process.env,STUDYHELPER_FIXTURE_PORT:'0'},stdio:['ignore','pipe','pipe']});
  try {
    const url=await new Promise((resolve,reject)=>{
      const timer=setTimeout(()=>reject(Error('fixture start timeout')),5000);
      child.once('error',reject);child.stdout.on('data',chunk=>{const match=String(chunk).match(/http:\/\/127\.0\.0\.1:\d+/);if(match){clearTimeout(timer);resolve(match[0]);}});
    });
    const response=await fetch(url+'/generic-no-weeks.html');
    assert.equal(response.status,200);assert.match(await response.text(),/线性代数|课表|课程/);
  } finally {child.kill();}
});

function candidateDraft(missing=false){
  const snapshot=sampleSnapshot(), candidate=sampleCandidate();
  if(missing){snapshot.regions[0].blocks[2].text=snapshot.regions[0].blocks[2].text.replace('1-16周 ','');candidate.entries[0].weeks='';candidate.entries[0].weeksEvidence=[];}
  const result=api.validateCourseCandidate(JSON.stringify(candidate),snapshot,snapshot.regions.flatMap(r=>r.blocks.map(b=>b.id)));
  assert.equal(result.ok,true,result.errors.join(';'));return result.draft;
}
test('same process task resumes weeks and final confirmation; stale runs, config and changed candidates fail',()=>{
  const task=new api.CourseImportTaskService(), draft=candidateDraft(true);
  task.start('commit','card','session');const first=task.bind('commit','snapshot-1','config-1');task.recognize(first);
  const preview=task.preview(first,draft);assert.equal(task.status(),'awaiting_weeks');
  assert.throws(()=>task.confirm(preview,'config-1',draft,'2026-09-01'));
  const resolved=api.resolveMissingCourseWeeks(draft,2,9);
  const filled=task.supplement(preview,resolved);assert.equal(task.status(),'awaiting_save');
  assert.throws(()=>task.confirm(preview,'config-1',resolved,'2026-09-01'));
  Object.assign(preview,filled);
  assert.throws(()=>task.confirm(preview,'changed',resolved,'2026-09-01'));
  task.confirm(preview,'config-1',resolved,'2026-09-01');task.requireConfirmation('commit',resolved,'2026-09-01','card','session');
  assert.throws(()=>task.requireConfirmation('commit',resolved,'2026-09-01','another-card','session'));
  assert.throws(()=>task.requireConfirmation('commit',resolved,'2026-09-02'));
  const altered=structuredClone(resolved);altered.entries[0].title='伪造';assert.throws(()=>task.confirm(preview,'config-1',altered,'2026-09-01'));
  const retry=task.bind('commit','snapshot-2','config-1');assert.notEqual(retry.runId,first.runId);
  assert.throws(()=>task.confirm(preview,'config-1',resolved,'2026-09-01'));
  assert.throws(()=>task.preview(first,draft));task.cancel('commit');assert.throws(()=>task.recognize(retry));
});
test('manual import has no synthetic conversation, receipt stays saved after cancellation and late invalidation',()=>{
  const task=new api.CourseImportTaskService(), draft=candidateDraft();task.start('manual','','');
  const binding=task.preview(task.bind('manual','snapshot',''),draft);assert.equal(binding.taskId,'manual');
  task.confirm(binding,'',draft,'2026-09-01');task.saved('wrong','receipt');assert.equal(task.status(),'confirmed');
  task.saved('manual','receipt');task.cancel('manual');task.invalidate('manual');assert.equal(task.status(),'saved');
  assert.throws(()=>task.confirm(binding,'',draft,'2026-09-01'));
});
test('framework loader failure has no fallback to the legacy loop',async()=>{
  const h=scriptedModel(()=>assert.fail('no model calls on load failure'));
  const service=new api.CourseAgentService(h.service,async()=>{throw Error('private loader error')});
  const out=await service.recognize(testConfig(),sampleSnapshot(),()=>{});
  assert.equal(out.errorCode,'runtime');assert.ok(!out.text.includes('private'));assert.equal(h.requests.length,0);
});
test('cancellation returns without waiting for stalled native request and does not dispatch late tools',async()=>{
  let release;const h=scriptedModel(()=>new Promise(resolve=>{release=resolve}));const agent=new api.CourseAgentService(h.service);
  const pending=agent.recognize(testConfig(),sampleSnapshot(),()=>{});await tick();agent.cancel();
  assert.equal((await pending).status,'cancelled');release(toolResponse(call('inspect_locked_page',{})));await tick();assert.equal(h.requests.length,1);
});
test('recognition graph has a distinct 32-request budget and no eighth-call chat cutoff',async()=>{
  let count=0,tools=0;const result=JSON.parse(await runCourseGraph(JSON.stringify({taskId:'task',runId:'run',messagesJson:'[]',toolsJson:JSON.stringify(api.courseExtractionTools())}),{
    isCancelled:()=>false,async complete(){count++;return JSON.stringify({status:'tools',toolCalls:[call('inspect_locked_page',{},'c'+count)]});},
    async execute(){tools++;return JSON.stringify({status:'continue',text:'{}'});}
  }));
  assert.equal(count,32);assert.equal(tools,32);assert.equal(result.errorCode,'budget');assert.equal(result.runId,'run');
});
test('migrated orchestration preserves the original loop results and tool feedback on evidence correction',async()=>{
  let legacy=execFileSync('git',['show','87c9c4f:entry/src/main/ets/services/CourseAgentService.ets'],{encoding:'utf8'});
  legacy=legacy.replace(/^import .*;\r?\n/gm,'').replace('export class CourseAgentService','export class LegacyCourseAgentService');
  const prefix=`import {api} from '${new URL('./course-agent-test-api.mjs',import.meta.url).href}';const {copyAIConfig,validateCourseCandidate}=api;`;
  const {LegacyCourseAgentService}=await import('data:text/javascript;base64,'+Buffer.from(prefix+stripTypeScriptTypes(legacy,{mode:'transform'})).toString('base64'));
  for(const missing of [false,true]){
    const snapshot=sampleSnapshot(), candidate=sampleCandidate(), invalid=sampleCandidate();invalid.entries[0].sections='5-6';
    if(missing){snapshot.regions[0].blocks[2].text=snapshot.regions[0].blocks[2].text.replace('1-16周 ','');candidate.entries[0].weeks='';candidate.entries[0].weeksEvidence=[];}
    const script=(_,n)=>toolResponse(n===1?call('inspect_locked_page',{},'i'):n===2?call('validate_schedule_candidate',invalid,'bad'):call('validate_schedule_candidate',candidate,'good'));
    const old=scriptedModel(script), next=scriptedModel(script);
    const before=await new LegacyCourseAgentService(old.service).recognize(testConfig(),snapshot,()=>{});
    const after=await new api.CourseAgentService(next.service).recognize(testConfig(),snapshot,()=>{});
    assert.equal(after.status,before.status);assert.deepEqual(after.draft,before.draft);assert.deepEqual(next.requests,old.requests);
  }
});
