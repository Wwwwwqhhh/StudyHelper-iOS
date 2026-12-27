import assert from 'node:assert/strict';
import test from 'node:test';
import { readFile } from 'node:fs/promises';
import { stripTypeScriptTypes } from 'node:module';
const { runGraph } = await import('../tools/agent-runtime/src/graph.mjs');
const definitions=['test_course_query','test_homework_query'].map(name=>({type:'function',function:{name,description:'anonymous',parameters:{type:'object',properties:{},required:[],additionalProperties:false}}}));
const request=(extra={})=>JSON.stringify({runId:'r1',sessionId:'s1',userText:'combine both',historyJson:'[]',nowDate:'2026-11-01',toolsJson:JSON.stringify(definitions),...extra});
const call=(name,id)=>({status:'tools',text:'',toolCalls:[{id,type:'function',function:{name,arguments:'{}'}}],reasoningContent:'provider-context'});
test('real graph runs two tools and returns matching call IDs to the model',async()=>{
  let round=0;const executed=[];
  const outcome=JSON.parse(await runGraph(request(),{
    async complete(messagesJson,toolsJson){const messages=JSON.parse(messagesJson);assert.deepEqual(JSON.parse(toolsJson),definitions);const step=round++;
      if(step===0)return JSON.stringify(call('test_course_query','course-call'));
      assert.ok(messages.some(m=>m.role==='tool'&&m.tool_call_id==='course-call'&&m.content.includes('math')));
      assert.equal(messages.find(m=>m.tool_calls)?.reasoning_content,'provider-context');
      if(step===1)return JSON.stringify(call('test_homework_query','homework-call'));
      assert.ok(messages.some(m=>m.role==='tool'&&m.tool_call_id==='homework-call'&&m.content.includes('algebra')));
      return JSON.stringify({status:'success',text:'combined-plan'});
    },async execute(name,args,id){executed.push([name,id]);assert.equal(args,'{}');return JSON.stringify({status:'ok',data:name==='test_course_query'?'math':'algebra',message:'',actionId:''});},isCancelled:()=>false
  }));
  assert.equal(outcome.status,'completed');assert.equal(outcome.text,'combined-plan');assert.equal(outcome.modelCalls,3);assert.equal(outcome.toolCalls,2);assert.deepEqual(executed,[['test_course_query','course-call'],['test_homework_query','homework-call']]);
});
test('plain chat makes one request and exposes no tools when disabled',async()=>{let rounds=0;const out=JSON.parse(await runGraph(request({toolsJson:'[]'}),{complete:async(m,t)=>{rounds++;assert.equal(t,'[]');return JSON.stringify({status:'success',text:'hello'});},execute:()=>assert.fail('no tool'),isCancelled:()=>false}));assert.equal(out.text,'hello');assert.equal(rounds,1);});
for(const [name,reply,code] of [
  ['unknown tool',call('unregistered','x'),'unknown_tool'],
  ['invalid JSON arguments',{...call('test_course_query','x'),toolCalls:[{id:'x',type:'function',function:{name:'test_course_query',arguments:'{bad'}}]},'tool_arguments'],
  ['multiple calls',{...call('test_course_query','x'),toolCalls:[...call('test_course_query','x').toolCalls,...call('test_homework_query','y').toolCalls]},'tool_response'],
  ['model failure',{status:'error',text:'authentication failed',errorCode:'authentication'},'authentication']
]) test(name+' cannot dispatch tools',async()=>{const out=JSON.parse(await runGraph(request(),{complete:async()=>JSON.stringify(reply),execute:()=>assert.fail('must not execute'),isCancelled:()=>false}));assert.equal(out.status,'error');assert.equal(out.errorCode,code);});
test('cancelled late model response cannot dispatch a tool',async()=>{let cancelled=false;const out=JSON.parse(await runGraph(request(),{complete:async()=>{cancelled=true;return JSON.stringify(call('test_course_query','x'));},execute:()=>assert.fail('late tool'),isCancelled:()=>cancelled}));assert.equal(out.status,'cancelled');});
test('request budget stops a repeating model',async()=>{let i=0;const out=JSON.parse(await runGraph(request(),{complete:async()=>JSON.stringify(call('test_course_query','c'+i++)),execute:async()=>JSON.stringify({status:'ok',data:[],message:'',actionId:''}),isCancelled:()=>false}));assert.equal(out.errorCode,'budget');assert.equal(out.modelCalls,8);});
test('tool error and pending import end this invocation without false success',async()=>{for(const status of ['error','waiting_user']){let rounds=0;const out=JSON.parse(await runGraph(request(),{complete:async()=>{rounds++;return JSON.stringify(call('test_course_query','x'));},execute:async()=>JSON.stringify({status,data:[],message:'specific result',actionId:status==='waiting_user'?'action-1':''}),isCancelled:()=>false}));assert.equal(out.status,status);assert.equal(rounds,1);assert.notEqual(out.text,'combined-plan');}});
test('native model bridge keeps the existing request and result protocol',async()=>{
  const files=['models/AIConfigModels.ets','models/AIChatModels.ets','services/AIConfigParser.ets','services/OpenAIChatService.ets','agent/AgentModelBridge.ets'];
  const parts=await Promise.all(files.map(async file=>(await readFile(new URL('../entry/src/main/ets/'+file,import.meta.url),'utf8')).replace(/^import\s+.*from\s+['"].*['"];?\r?\n/gm,'')));
  const {AgentModelBridge,OpenAIChatService}=await import('data:text/javascript;base64,'+Buffer.from(stripTypeScriptTypes(parts.join('\n'),{mode:'transform'})).toString('base64'));
  const config={schemaVersion:1,activeProfile:'test',connectTimeoutMs:1200,readTimeoutMs:8000,profiles:[{id:'test',displayName:'test',provider:'custom',protocol:'openai-chat-completions',baseUrl:'https://example.com/v1',model:'existing-model',credentialId:'ref',supportsAudioInput:false,supportsToolCalling:true,enableThinking:true}]};
  let sent;const bridge=new AgentModelBridge(new OpenAIChatService({send:async r=>{sent=r;return {statusCode:200,body:JSON.stringify({choices:[{finish_reason:'stop',message:{content:'answer'}}]})};},cancel(){}},{getKey:()=> 'anonymous-test-key'}),config);
  const result=JSON.parse(await bridge.complete('[{"role":"user","content":"hello"}]',JSON.stringify(definitions)));
  assert.equal(result.text,'answer');assert.equal(sent.url,'https://example.com/v1/chat/completions');const body=JSON.parse(sent.body);assert.equal(body.model,'existing-model');assert.equal(body.enable_thinking,true);assert.equal(body.parallel_tool_calls,false);assert.equal(body.max_tokens,3072);assert.deepEqual(body.tools,definitions);
});
