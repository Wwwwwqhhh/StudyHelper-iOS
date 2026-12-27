import assert from 'node:assert/strict';
import test from 'node:test';
import { readFile } from 'node:fs/promises';
import { stripTypeScriptTypes } from 'node:module';
const root=new URL('../',import.meta.url);
const graph=await import(process.env.WRONG_AGENT_BUNDLED ? new URL('entry/src/main/ets/agent/generated/agent-runtime.js',root) : new URL('tools/agent-runtime/src/graph.mjs',root));
const nativeFixture={graph,version:1,cancels:0,send:undefined,config:{schemaVersion:1,activeProfile:'t',connectTimeoutMs:10000,readTimeoutMs:10000,profiles:[{id:'t',displayName:'test',provider:'custom',protocol:'openai-chat-completions',baseUrl:'https://fixture.invalid/v1',model:'gpt-4o',credentialId:'private-credential',supportsToolCalling:true,supportsAudioInput:false,supportsImageInput:true}]}};
globalThis.__wrongAgentNativeFixture=nativeFixture;
const paths=['models/WrongQuestionModels.ets','models/AIConfigModels.ets','models/AIChatModels.ets','services/AIConfigParser.ets','services/ChatAttachment.ets','services/ExistingConnectionWebSearch.ets','services/OpenAIChatService.ets','agent/AgentModelBridge.ets','services/WrongQuestionReviewAgentService.ets','services/WrongQuestionTitleAgentService.ets','services/WrongQuestionReviewNative.ets'];
let src='';for(const path of paths)src+=(await readFile(new URL('entry/src/main/ets/'+path,root),'utf8').catch(()=>'' )).replace(/^import[\s\S]*?from\s+['"][^'"]+['"];?\r?\n/gm,'')+'\n';
const prelude=`const nativeFixture=globalThis.__wrongAgentNativeFixture;
const aiConfigService={getResult:()=>({status:'configured',config:nativeFixture.config}),getActiveProfile:()=>nativeFixture.config.profiles[0],getVersion:()=>nativeFixture.version};
const aiCredentialStore={getKey:()=> 'private-key'};
const loadAgentGraph=async()=>nativeFixture.graph;
class NativeAIHttpTransport{async send(request){return await nativeFixture.send(request)} cancel(){nativeFixture.cancels++}}\n`;
const api=await import('data:text/javascript;base64,'+Buffer.from(prelude+stripTypeScriptTypes(src,{mode:'transform'})).toString('base64'));
const q=(id,folderId=7)=>({id,folderId,title:'知识点'+id,content:{text:'题干'+id,images:[]},answer:'secret answer',notes:'private note',sourceKey:id,review:{ease:2.5,intervalDays:3,repetitions:1,dueAt:1,wrongCount:2,lastGradedAt:3},lastAnsweredAt:3,lastWrongAt:2});
const call=(name,args)=>({status:'tools',toolCalls:[{id:'call',type:'function',function:{name,arguments:JSON.stringify(args)}}]});
function fixture(responses,questions=[q('a'),q('b')]){
 let cancelled=false;const messages=[];let modelCalls=0;
 const model={async complete(raw){messages.push(JSON.parse(raw));modelCalls++;return JSON.stringify(responses.shift()??call('query_wrong_review_stats',{}));},cancel(){cancelled=true}};
 const store={async listQuestions(){return structuredClone(questions)},async readQuestion(id){return structuredClone(questions.find(x=>x.id===id))}};
 const service=new api.WrongQuestionReviewAgentService(store,model,async()=>graph);
 return {service,store,messages,questions,get modelCalls(){return modelCalls},get cancelled(){return cancelled}};
}
test('real graph queries current-folder records and returns fixed model-selected order',async()=>{
 assert.equal(typeof api.WrongQuestionReviewAgentService,'function');
 const f=fixture([call('query_wrong_review_stats',{}),call('list_wrong_review_candidates',{offset:0,limit:20}),call('read_wrong_review_question',{id:'b'}),call('save_wrong_review_plan',{ids:['b','a'],reason:'先复习反复出错，再兼顾覆盖。'})]);
 assert.deepEqual(await f.service.plan(7,2),['b','a']);assert.equal(f.modelCalls,4);
 const results=f.messages.at(-1).filter(m=>m.role==='tool').map(m=>JSON.parse(m.content));
 assert.equal(results[0].data.total,2);assert.equal(results[1].data.items[0].review.wrongCount,2);
 assert.equal(results[2].data.content.text,'题干b');
 assert.doesNotMatch(JSON.stringify(f.messages),/secret answer|private note/);
});
for(const ids of [['a','a'],['a','foreign'],['a'],['a','b','c']])test('controlled plan rejects invalid ids '+JSON.stringify(ids),async()=>{
 const f=fixture([call('save_wrong_review_plan',{ids,reason:'测试'})],[q('a'),q('b'),q('foreign',8)]);
 await assert.rejects(f.service.plan(7,2));
});
test('cross-folder read and extra tool arguments reject before exposing data',async()=>{
 for(const args of [{id:'foreign'},{id:'a',folderId:8}]){
 const f=fixture([call('read_wrong_review_question',args)],[q('a'),q('foreign',8)]);await assert.rejects(f.service.plan(7,1));assert.equal(f.messages.length,1);}
});
test('deleted question invalidates submitted plan',async()=>{
 const f=fixture([call('query_wrong_review_stats',{}),call('save_wrong_review_plan',{ids:['a','b'],reason:'测试'})]);
 const original=f.service.complete.bind(f.service);f.service.complete=async(...args)=>{const result=await original(...args);if(f.modelCalls===2)f.questions.pop();return result};
 await assert.rejects(f.service.plan(7,2));
});
test('cancel discards in-flight response and budget stops repeated read loop',async()=>{
 const f=fixture([]);const pending=f.service.plan(7,1);f.service.cancel();await assert.rejects(pending);assert.equal(f.cancelled,true);
 const loop=fixture([]);await assert.rejects(loop.service.plan(7,1),/上限|预算/);assert.ok(loop.modelCalls<=10);
});
test('unconfigured or text-only model response fails without local fallback',async()=>{
 const f=fixture([{status:'success',text:'请选择a'}]);await assert.rejects(f.service.plan(7,1));
 for(const count of [0,-1,3,1.5]){const invalid=fixture([]);await assert.rejects(invalid.service.plan(7,count));assert.equal(invalid.modelCalls,0)}
});
test('title graph maps batch by sourceKey, preserves omissions and never pretends to see unsupported images',async()=>{
 assert.equal(typeof graph.runWrongQuestionTitleGraph,'function');let calls=0;
 const result=JSON.parse(await graph.runWrongQuestionTitleGraph(JSON.stringify({items:[{sourceKey:'a',text:'求导',imageCount:0,imageReady:false},{sourceKey:'b',text:'积分',imageCount:0,imageReady:false},{sourceKey:'c',text:'',imageCount:1,imageReady:false}]}),{isCancelled:()=>false,async complete(messages){calls++;assert.doesNotMatch(messages,/"sourceKey":"c"/);return JSON.stringify({status:'success',text:'{"titles":[{"sourceKey":"b","title":"定积分求值"}]}'})}}));
 assert.deepEqual(result.titles,[{sourceKey:'b',title:'定积分求值'}]);assert.equal(calls,1);
});
test('title graph rejects duplicate mapping and preserves successful batches on later failure',async()=>{
 let calls=0;const items=[{sourceKey:'a',text:'求导',imageCount:0,imageReady:false},{sourceKey:'b',text:'',imageCount:1,imageReady:true}];
 const result=JSON.parse(await graph.runWrongQuestionTitleGraph(JSON.stringify({items}),{isCancelled:()=>false,async complete(_m,_t,_f,key){calls++;if(key)return JSON.stringify({status:'error',text:'失败'});return JSON.stringify({status:'success',text:'{"titles":[{"sourceKey":"a","title":"求导练习"}]}'})}}));
 assert.deepEqual(result.titles,[{sourceKey:'a',title:'求导练习'}]);assert.equal(calls,2);
 const dup=JSON.parse(await graph.runWrongQuestionTitleGraph(JSON.stringify({items:items.slice(0,1)}),{isCancelled:()=>false,async complete(){return JSON.stringify({status:'success',text:'{"titles":[{"sourceKey":"a","title":"甲"},{"sourceKey":"a","title":"乙"}]}'})}}));assert.deepEqual(dup.titles,[]);
});
test('production bridge sends tool loop and title image through existing chat transport',async()=>{
 const bodies=[];let requests=0;const config={schemaVersion:1,activeProfile:'t',connectTimeoutMs:10000,readTimeoutMs:10000,profiles:[{id:'t',displayName:'test',provider:'custom',protocol:'openai-chat-completions',baseUrl:'https://fixture.invalid/v1',model:'gpt-4o',credentialId:'private-credential',supportsToolCalling:true,supportsAudioInput:false,supportsImageInput:true}]};
 const service=new api.OpenAIChatService({cancel(){},async send(req){const body=JSON.parse(req.body);bodies.push(body);requests++;const tool=body.tools?call('save_wrong_review_plan',{ids:['a'],reason:'优先到期'}).toolCalls:undefined;return {statusCode:200,body:JSON.stringify({choices:[{message:{content:tool?null:'{"titles":[{"sourceKey":"image","title":"电路分析练习"}]}',tool_calls:tool},finish_reason:tool?'tool_calls':'stop'}]})}}},{getKey:()=> 'private-key'});
 const bridge=new api.AgentModelBridge(service,config);
 const review=new api.WrongQuestionReviewAgentService({async listQuestions(){return [q('a')]},async readQuestion(){return q('a')}},bridge,async()=>graph);
 assert.deepEqual(await review.plan(7,1),['a']);
 assert.equal(typeof api.WrongQuestionTitleAgentService,'function');
 const title=new api.WrongQuestionTitleAgentService(bridge,async()=>graph,async()=>[{name:'question.png',text:'',mime:'image/png',base64:'AAAA'},{name:'question-2.png',text:'',mime:'image/png',base64:'BBBB'}]);
 const items=await title.generate([{sourceKey:'image',title:'课程作业1',titlePending:true,content:{text:'',images:['file:///local/question.png','file:///local/question-2.png']}}]);
 assert.equal(items[0].title,'电路分析练习');assert.equal(items[0].titlePending,false);
 assert.equal(bodies[1].messages.at(-1).content[1].image_url.url,'data:image/png;base64,AAAA');
 assert.equal(bodies[1].messages.at(-1).content[2].image_url.url,'data:image/png;base64,BBBB');
 assert.doesNotMatch(JSON.stringify(bodies),/private-key|private-credential|file:\/\/\/local/);assert.equal(requests,2);
});
test('title service preserves fallback on missing mapping, unreadable image and model failure',async()=>{
 assert.equal(typeof api.WrongQuestionTitleAgentService,'function');
 const input=[{sourceKey:'a',title:'后备1',titlePending:true,content:{text:'纯文本',images:[]}},{sourceKey:'b',title:'后备2',titlePending:true,content:{text:'',images:['file:///bad']}}];
 const title=new api.WrongQuestionTitleAgentService({async complete(){return '{"status":"error"}'},cancel(){}},async()=>graph,async()=>undefined);
 assert.deepEqual(await title.generate(input),input);assert.equal(input[0].titlePending,true);
});
test('select-all exposes complete current-folder ID index beyond candidate paging budget',async()=>{
 const questions=Array.from({length:601},(_,i)=>q('question-'+i));let observed;
 const f=fixture([call('query_wrong_review_stats',{}),call('save_wrong_review_plan',{ids:questions.map(x=>x.id).reverse(),reason:'全部题保留，当前页反复错误优先'})],questions);
 const result=await f.service.plan(7,601);observed=JSON.parse(f.messages[1].at(-1).content).data;
 assert.equal(observed.allIds.length,601);assert.equal(result.length,601);assert.equal(result[0],'question-600');
});
test('native task-owned cancel and late completion cannot cancel or clear a successor',async()=>{
 const store={async listQuestions(){return [q('a')]},async readQuestion(){return q('a')}};
 const pending=[];let entered;let waitForEntry=new Promise(resolve=>entered=resolve);
 nativeFixture.send=()=>new Promise(resolve=>{pending.push(resolve);entered()});
 const first=api.createWrongQuestionReviewTask(store);const firstRun=first.plan(7,1);const firstRejected=assert.rejects(firstRun,/取消/);await waitForEntry;
 waitForEntry=new Promise(resolve=>entered=resolve);
 const second=api.createWrongQuestionReviewTask(store);const secondRun=second.plan(7,1);await waitForEntry;
 const reply={statusCode:200,body:JSON.stringify({choices:[{message:{content:null,tool_calls:call('save_wrong_review_plan',{ids:['a'],reason:'按记录优先'}).toolCalls},finish_reason:'tool_calls'}]})};
 first.cancel();pending[0](reply);await firstRejected;pending[1](reply);assert.deepEqual(await secondRun,['a']);
 // A third task remains cancellable after old finally paths finished.
 waitForEntry=new Promise(resolve=>entered=resolve);const third=api.createWrongQuestionReviewTask(store);const thirdRun=third.plan(7,1);const thirdRejected=assert.rejects(thirdRun,/取消/);await waitForEntry;api.cancelWrongQuestionReview(store);pending[2](reply);await thirdRejected;
});
test('external import cancellation after a title batch prevents every later model request',async()=>{
 let cancelled=false;let calls=0;
 const model={cancel(){},async complete(){calls++;cancelled=true;return JSON.stringify({status:'success',text:'{"titles":[{"sourceKey":"a","title":"函数求导"}]}'})}};
 const service=new api.WrongQuestionTitleAgentService(model,async()=>graph,async()=>undefined,()=>cancelled);
 const input=Array.from({length:21},(_,i)=>({sourceKey:i===0?'a':'q'+i,title:'后备'+i,titlePending:true,content:{text:'求导题'+i,images:[]}}));
 assert.deepEqual(await service.generate(input),input);assert.equal(calls,1);assert.equal(service.isCancelled(),true);
 const stopped=new api.WrongQuestionTitleAgentService(model,async()=>graph,async()=>{throw Error('cancelled import must not read images')},()=>true);
 assert.deepEqual(await stopped.generate([{sourceKey:'image',title:'后备',titlePending:true,content:{text:'',images:['file:///question.png']}}]),[{sourceKey:'image',title:'后备',titlePending:true,content:{text:'',images:['file:///question.png']}}]);assert.equal(calls,1);
});
test('mixed text and two images retain text and both images through the real model bridge',async()=>{
 let body;const service=new api.OpenAIChatService({cancel(){},async send(request){body=JSON.parse(request.body);return {statusCode:200,body:JSON.stringify({choices:[{message:{content:'{"titles":[{"sourceKey":"mixed","title":"几何图形证明"}]}'},finish_reason:'stop'}]})}}},{getKey:()=> 'private-key'});
 const bridge=new api.AgentModelBridge(service,nativeFixture.config);let reads=0;
 const title=new api.WrongQuestionTitleAgentService(bridge,async()=>graph,async()=>{reads++;return [{name:'one.png',text:'',mime:'image/png',base64:'AAAA'},{name:'two.png',text:'',mime:'image/png',base64:'BBBB'}]});
 const result=await title.generate([{sourceKey:'mixed',title:'后备',titlePending:true,content:{text:'第3题：如图证明',images:['file:///one.png','file:///two.png']}}]);
 assert.equal(reads,1);assert.equal(result[0].title,'几何图形证明');assert.equal(result[0].titlePending,false);
 const content=body.messages.at(-1).content;assert.match(content[0].text,/第3题：如图证明/);assert.equal(content[1].image_url.url,'data:image/png;base64,AAAA');assert.equal(content[2].image_url.url,'data:image/png;base64,BBBB');
});
test('review retains the existing chat service safe error text and code',async()=>{
 const response={status:'error',text:'模型认证失败（HTTP401）',errorCode:'authentication'};
 const f=fixture([response]);await assert.rejects(f.service.plan(7,1),/模型认证失败（HTTP401）/);
 const result=JSON.parse(await graph.runWrongQuestionReviewGraph('{"count":1,"total":1}',{isCancelled:()=>false,complete:async()=>JSON.stringify(response)}));
 assert.equal(result.error,'模型认证失败（HTTP401）');assert.equal(result.errorCode,'authentication');assert.deepEqual(result.ids,[]);
});
