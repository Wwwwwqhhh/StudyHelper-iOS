import assert from 'node:assert/strict';
import test from 'node:test';
import { readFile } from 'node:fs/promises';
import { stripTypeScriptTypes } from 'node:module';
import { runGraph } from '../tools/agent-runtime/src/graph.mjs';
import { api as production, testConfig } from './course-agent-test-api.mjs';
import { parseChatMarkdown } from '../entry/src/main/ets/services/ChatMarkdown.js';
const paths=['services/KnowledgeCitations.ets','agent/KnowledgeTools.ets'];
const source=(await Promise.all(paths.map(async p=>(await readFile(new URL('../entry/src/main/ets/'+p,import.meta.url),'utf8')).replace(/^import[^\n]+\n/gm,'')))).join('\n');
const api=await import('data:text/javascript;base64,'+Buffer.from(stripTypeScriptTypes(source,{mode:'transform'})).toString('base64'));
const hit={id:'chunk-1',documentId:'doc-1',revisionId:'revision-1',courseId:'math',courseName:'高数',title:'导数资料',heading:'链式法则',text:'复合函数求导需要乘以内层导数。',index:0,page:3,score:1};
test('native markdown preserves controlled citation target and ordinary links',()=>{
 const runs=parseChatMarkdown('[K1](knowledge://K1) [网页](https://example.com)').flatMap(b=>b.runs);
 assert.equal(runs.find(r=>r.text==='K1').url,'knowledge://K1');assert.equal(runs.find(r=>r.text==='网页').url,'https://example.com');
});
test('tool validates arguments, respects scope and returns bounded source data without paths',async()=>{
 const calls=[];const tools=new api.KnowledgeTools(()=>({search:async(...args)=>{calls.push(args);return [{...hit,filePath:'/private/file'}]}}));
 const result=JSON.parse(await tools.execute('search_course_knowledge',JSON.stringify({query:'复合函数',courseId:'math'}),'c'));
 assert.deepEqual(calls,[['复合函数','math',5]]);assert.equal(result.data[0].citationId,'K1');assert.doesNotMatch(JSON.stringify(result),/private|filePath/);
 await assert.rejects(tools.execute('search_course_knowledge','{"query":"x","path":"file:///x"}','c'));
 const text=api.appendKnowledgeCitations('解释 [K1]，未知 [K9] 和 [假来源](knowledge://K9)',tools.hits,'m');
 assert.equal(api.knowledgeCitations(text).length,1);assert.equal(api.knowledgeCitations(text)[0].excerpt,hit.text);
 assert.match(api.knowledgeReplyBody(text),/knowledge:\/\/K1/);assert.doesNotMatch(api.knowledgeReplyBody(text),/knowledge:\/\/K9/);
 assert.equal(api.resolveKnowledgeCitation(text,'file:///etc/passwd'),undefined);
 assert.equal(api.resolveKnowledgeCitation(text,'knowledge://K1').revisionId,'revision-1');
 assert.equal(api.knowledgeCitations(api.appendKnowledgeCitations('没有引用',tools.hits,'m')).length,0);
});
test('empty, unavailable, denied and cancelled reads never become evidence',async()=>{
 for(const store of [undefined,{search:async()=>[]}]){
  const tools=new api.KnowledgeTools(()=>store);const result=JSON.parse(await tools.execute('search_course_knowledge','{"query":"量子"}','c'));
  assert.equal(result.status,'empty');assert.equal(tools.hits.length,0);assert.match(result.message,/暂无|不可用/);
 }
 let allowed=false,reads=0;const denied=new api.KnowledgeTools(()=>({search:async()=>{reads++;return [hit]}}),()=>allowed);
 assert.equal(JSON.parse(await denied.execute('search_course_knowledge','{"query":"导数"}','c')).status,'empty');assert.equal(reads,0);
 allowed=true;let finish;const tools=new api.KnowledgeTools(()=>({search:()=>new Promise(r=>finish=r)}),()=>allowed);
 const pending=tools.execute('search_course_knowledge','{"query":"导数"}','c');allowed=false;finish([hit]);await pending;assert.equal(tools.hits.length,0);
});

test('complete retrieved derivations reach the model and survive citation snapshots without truncation',async()=>{
 const text='例题：求发送窗口上限。\n'+('中间推导须结合接收窗口和拥塞窗口的约束。'.repeat(230))+'\n最终解答：发送窗口上限为8KB。';
 assert.ok(text.length>3500&&text.length<18000);
 const tools=new api.KnowledgeTools(()=>({search:async()=>[{...hit,text}]}));
 const result=JSON.parse(await tools.execute('search_course_knowledge','{"query":"发送窗口"}','long'));
 assert.equal(result.status,'ok');assert.equal(result.data[0].text,text);
 const saved=api.appendKnowledgeCitations('结论依据 [K1]',tools.hits,'long-message');
 assert.equal(api.resolveKnowledgeCitation(saved,'knowledge://K1').excerpt,text);
});

test('atomic context returned beyond five primary hits is retained as a complete group',async()=>{
 const found=Array.from({length:6},(_,index)=>({...hit,id:'page-'+index,index,page:index+1,text:index===5?'解答：跨页条件共同决定结论。':'例题条件与推导 '+index}));
 const tools=new api.KnowledgeTools(()=>({search:async()=>found}));
 const result=JSON.parse(await tools.execute('search_course_knowledge','{"query":"例题条件"}','group'));
 assert.equal(result.status,'ok');assert.equal(result.data.length,6);
 assert.equal(result.data.at(-1).text,found.at(-1).text);
});

test('atomic context exceeding the remaining turn budget is rejected whole without partial evidence',async()=>{
 let call=0;const initial=[{...hit,id:'large-1',text:'甲'.repeat(9000)},{...hit,id:'large-2',text:'乙'.repeat(9000)}];
 const tools=new api.KnowledgeTools(()=>({search:async()=>call++===0?initial:[{...hit,id:'overflow',text:'需要另一个完整条件。'}]}));
 const accepted=JSON.parse(await tools.execute('search_course_knowledge','{"query":"条件"}','first'));
 assert.equal(accepted.status,'ok');assert.deepEqual(accepted.data.map(item=>item.text),initial.map(item=>item.text));
 const rejected=JSON.parse(await tools.execute('search_course_knowledge','{"query":"另一个条件"}','second'));
 assert.equal(rejected.status,'empty');assert.deepEqual(rejected.data,[]);assert.equal(tools.hits.length,2);
 assert.match(rejected.message,/完整|缩小/);
});
test('course names resolve to real IDs, explicit user scope wins and ambiguous names never mix sources',async()=>{
 const courses=[{id:'network',name:'计算机网络'},{id:'database',name:'数据库'}];const calls=[];
 const store={listCourses:async()=>courses,search:async(q,id)=>{calls.push(id);return [{...hit,courseId:id||'network',courseName:id==='database'?'数据库':'计算机网络'}]}};
 const tools=new api.KnowledgeTools(()=>store,()=>true,'请讲计算机网络中的连接');
 assert.equal(JSON.parse(await tools.execute('search_course_knowledge','{"query":"连接"}','c')).status,'ok');assert.deepEqual(calls,['network']);
 const conflict=JSON.parse(await tools.execute('search_course_knowledge','{"query":"连接","courseId":"database"}','c'));assert.equal(conflict.status,'empty');assert.equal(calls.length,1);
 const named=new api.KnowledgeTools(()=>store);await named.execute('search_course_knowledge','{"query":"连接","courseName":"数据库"}','c');assert.equal(calls.at(-1),'database');
 const ambiguous=new api.KnowledgeTools(()=>({...store,listCourses:async()=>[...courses,{id:'other-network',name:'计算机网络'}]}));
 const result=JSON.parse(await ambiguous.execute('search_course_knowledge','{"query":"连接","courseName":"计算机网络"}','c'));assert.equal(result.status,'empty');assert.match(result.message,/课程|明确/);assert.equal(ambiguous.hits.length,0);
 const fuzzy=JSON.parse(await named.execute('search_course_knowledge','{"query":"连接","courseName":"计算机"}','c'));assert.equal(fuzzy.status,'empty');
});
for(const mode of ['regular','deep','exam'])test(mode+' executes real LangGraph search and only cited hits generate snapshots',async()=>{
 const tools=new api.KnowledgeTools(()=>({search:async()=>[hit,{...hit,id:'unused'}]}));let calls=0;
 const result=JSON.parse(await runGraph(JSON.stringify({runId:mode,sessionId:'s',userText:'导数',historyJson:'[]',toolsJson:JSON.stringify([api.knowledgeSearchDefinition()])}),{
  async complete(){return JSON.stringify(calls++===0?{status:'tools',toolCalls:[{id:'search',type:'function',function:{name:'search_course_knowledge',arguments:'{"query":"导数"}'}}]}:{status:'success',text:'链式法则 [K1]'})},
  execute:(...args)=>tools.execute(...args),isCancelled:()=>false
 }));assert.equal(result.status,'completed');assert.equal(calls,2);
 assert.equal(api.knowledgeCitations(api.appendKnowledgeCitations(result.text,tools.hits,'m')).length,1);
});
test('exam new questions hide sources, feedback exposes only used snapshots, old excerpt survives serialization',()=>{
 const hidden=api.appendKnowledgeCitations('请作答 [K1]',[hit],'m',true);assert.equal(api.knowledgeCitations(hidden).length,0);assert.doesNotMatch(hidden,/\[K1\]|knowledge:\/\//);
 assert.equal(api.deferredKnowledgeHits(hidden)[0].revisionId,'revision-1');
 assert.equal(api.knowledgeReplyBody(hidden),'请作答 ');
 const saved=api.appendKnowledgeCitations('反馈 [K1]',[hit],'m');hit.text='replacement';assert.equal(api.knowledgeCitations(JSON.parse(JSON.stringify(saved)))[0].excerpt,'复合函数求导需要乘以内层导数。');
});
for(const mode of ['regular','deep','exam'])test('production AIConversation '+mode+' registers and executes retrieval through existing graph',async()=>{
 let calls=0;const requests=[];const config=testConfig();
 const state={topic:'导数',foundation:'',currentPoint:'',summary:'',phase:'teaching',coveredPoints:[],reviewPoints:[]};
 const service={cancel(){},async complete(_config,messages,tools){requests.push({messages,tools});
  if(calls++===0){assert.ok(tools.some(t=>t.function.name==='search_course_knowledge'));return {status:'tools',toolCalls:[{id:'k',type:'function',function:{name:'search_course_knowledge',arguments:'{"query":"导数"}'}}]};}
  if(tools.length===1 && tools[0].function.name==='update_learning_progress')return {status:'tools',toolCalls:[{id:'p',type:'function',function:{name:'update_learning_progress',arguments:JSON.stringify(state)}}]};
  if(tools.length===1 && tools[0].function.name==='review_learning_answer')return {status:'tools',toolCalls:[{id:'r',type:'function',function:{name:'review_learning_answer',arguments:'{"verdict":"not_answering","mistakes":[],"feedback":"未作答"}'}}]};
  return {status:'success',text:'解释 [K1]'};
 }};
 const repository={readTutoringState:async()=>JSON.stringify(state),queryLearningNotebook:async()=>'{"status":"ok","data":[]}'};
 const conversation=new production.AIConversation(service,()=>repository,async()=>({runGraph}),()=>true,()=>({search:async()=>[{...hit,text:'资料原文'}]}));
 const reply=await conversation.send(config,'讲解导数','','s',false,undefined,mode!=='regular',mode);
 assert.equal(reply.status,'success');assert.equal(api.knowledgeCitations(reply.text).length,mode==='exam'?0:1);
 assert.ok(requests.some(r=>r.messages.some(m=>m.role==='tool'&&m.content.includes('资料原文'))));
});
test('ordinary chat reuses read-only notebook query and enforces its permission without exposing record tools',async()=>{
 for(const permitted of [true,false]){
  let reads=0,calls=0;const config=testConfig();config.profiles[0].toolPermissions={query_learning_notebook:permitted};
  const service={cancel(){},async complete(_c,_m,tools){const names=tools.map(t=>t.function.name);assert.equal(names.includes('query_learning_notebook'),permitted);assert.ok(!names.includes('record_learning_mistake'));
   if(permitted&&calls++===0)return {status:'tools',toolCalls:[{id:'n',type:'function',function:{name:'query_learning_notebook',arguments:'{"folderId":0,"subject":"高数"}'}}]};
   return {status:'success',text:'学习记录仅用于分析薄弱点。'};
  }};
  const conversation=new production.AIConversation(service,()=>({queryLearningNotebook:async(folder,subject)=>{reads++;assert.equal(folder,0);assert.equal(subject,'高数');return '{"status":"ok","data":[]}';}}),async()=>({runGraph}));
  assert.equal((await conversation.send(config,'查高数错题','','s')).status,'success');assert.equal(reads,permitted?1:0);
 }
});
test('reset discards an in-flight retrieval and cannot write citations into the next session',async()=>{
 let entered,finish,cancelled=0;const started=new Promise(r=>entered=r);
 const service={cancel(){cancelled++;},async complete(){return {status:'tools',toolCalls:[{id:'k',type:'function',function:{name:'search_course_knowledge',arguments:'{"query":"导数"}'}}]};}};
 const conversation=new production.AIConversation(service,()=>undefined,async()=>({runGraph}),()=>true,()=>({search:()=>{entered();return new Promise(r=>finish=r);}}));
 const pending=conversation.send(testConfig(),'导数','','old');await started;conversation.reset();finish([hit]);assert.equal((await pending).status,'cancelled');assert.equal(conversation.isBusy(),false);assert.ok(cancelled>0);
});
test('binary attachment uses bounded text retrieval only with total and source permissions enabled',async()=>{
 for(const permitted of [true,false]){
  let reads=0;const config=testConfig();config.profiles[0].toolPermissions={search_course_knowledge:permitted};
  const service={cancel(){},async complete(_c,messages,tools,_limit,_force,attachment){assert.equal(tools.length,0);assert.equal(attachment.base64,'AAAA');assert.equal(messages[0].content.includes('资料原文'),permitted);return {status:'success',text:'解释 [K1]'};}};
  const conversation=new production.AIConversation(service,()=>undefined,async()=>({runGraph}),()=>true,()=>({search:async()=>{reads++;return [{...hit,text:'资料原文'}];}}));
  const result=await conversation.send(config,'解释导数','','s',true,{name:'image.png',mime:'image/png',text:'',base64:'AAAA'});
  assert.equal(result.status,'success');assert.equal(reads,permitted?1:0);assert.equal(api.knowledgeCitations(result.text).length,permitted?1:0);
 }
});
test('exam restores only deferred cited snapshots and reveals the old excerpt on feedback',async()=>{
 const old={...hit,text:'旧版原文'};const hidden=api.appendKnowledgeCitations('练习题 [K1]',[old],'old',true);
 const state={topic:'导数',foundation:'',currentPoint:'',summary:'',phase:'reviewing',coveredPoints:[],reviewPoints:[]};
 const service={cancel(){},async complete(_c,messages,tools){
  if(tools.length===1&&tools[0].function.name==='update_learning_progress')return {status:'tools',toolCalls:[{id:'p',type:'function',function:{name:'update_learning_progress',arguments:JSON.stringify(state)}}]};
  assert.match(messages[0].content,/旧版原文/);assert.doesNotMatch(JSON.stringify(messages.slice(1)),/课程资料快照/);return {status:'success',text:'反馈依据 [K1]'};
 }};
 const conversation=new production.AIConversation(service,()=>({readTutoringState:async()=>JSON.stringify(state)}),async()=>({runGraph}),()=>true,()=>({search:async()=>[]}));
 conversation.restore([{role:'user',content:'请出题'},{role:'assistant',content:hidden}]);
 const result=await conversation.send(testConfig(),'我的作答是2','','s',false,undefined,true,'exam');assert.equal(result.status,'success');assert.equal(api.knowledgeCitations(result.text)[0].excerpt,'旧版原文');
});
async function reviewedExamFixture(answer,wrong=false){
 const old={...hit,text:'平方函数导数为2x',id:'derivative'};const unused={...hit,text:'第二份资料未用于反馈',id:'unused'};
 const hidden=api.appendKnowledgeCitations('练习题：求y=x²的导数 [K1]，另一题 [K2]',[old,unused],'old',true);
 const state={topic:'导数',foundation:'',currentPoint:'',summary:'',phase:'reviewing',coveredPoints:[],reviewPoints:[]};
 const service={cancel(){},async complete(_c,_messages,tools){
  const name=tools.length===1?tools[0].function.name:'';
  if(name==='update_learning_progress')return {status:'tools',toolCalls:[{id:'p',type:'function',function:{name,arguments:JSON.stringify(state)}}]};
  if(name==='review_learning_answer')return {status:'tools',toolCalls:[{id:'r',type:'function',function:{name,arguments:JSON.stringify({verdict:'wrong',mistakes:[{sourceIndex:0,subject:'高数',title:'平方函数求导',correctAnswer:'2x',explanation:'由幂函数求导法则，x²的导数为2x，作答x漏乘了指数2。',knowledgePoints:['幂函数求导'],verdict:'wrong'}],feedback:'导数应为2x'})}}]};
  return {status:'success',text:answer};
 }};
 const repository={readTutoringState:async()=>JSON.stringify(state),...(wrong?{queryLearningNotebook:async()=>'{"status":"ok","data":[]}'}:{})};
 const conversation=new production.AIConversation(service,()=>repository,async()=>({runGraph}),()=>true,()=>({search:async()=>[]}));
 conversation.restore([{role:'user',content:'请出题'},{role:'assistant',content:hidden}]);
 return conversation.send(testConfig(),'x','','s',false,undefined,true,'exam');
}
test('mandatory wrong-answer review retains only evidence supporting the rewritten answer',async()=>{
 const result=await reviewedExamFixture('导数应为2x [K1]。',true);assert.equal(result.status,'success');assert.match(result.text,/参考解答：2x/);
 assert.deepEqual(api.knowledgeCitations(result.text).map(c=>c.chunkId),['derivative']);assert.equal(JSON.parse(result.learningMistakesJson).length,1);
 const unrelated=await reviewedExamFixture('下一题：另一种方法求题 [K2]。',true);assert.equal(api.knowledgeCitations(unrelated.text).length,0);
});
test('reviewing first-question feedback stays visible while mixed new-question evidence remains deferred',async()=>{
 const feedback=await reviewedExamFixture('第一题反馈：正确，导数为2x [K1]。');assert.equal(feedback.status,'success');assert.equal(api.knowledgeCitations(feedback.text).length,1);
 const mixed=await reviewedExamFixture('第一题反馈：正确，导数为2x [K1]。\n下一题：求新的导数 [K2]。');
 assert.deepEqual(api.knowledgeCitations(mixed.text).map(c=>c.chunkId),['derivative']);assert.deepEqual(api.deferredKnowledgeHits(mixed.text).map(c=>c.id),['unused']);
 assert.doesNotMatch(api.knowledgeReplyBody(mixed.text),/knowledge:\/\/K2/);
});
test('production conversation resolves the longest complete course name without conflating real multiple courses',async()=>{
 const courses=[{id:'full',name:'高等数学'},{id:'upper',name:'高等数学（上）'}];const reads=[];
 async function send(text,args){let calls=0;const service={cancel(){},async complete(){return calls++===0?{status:'tools',toolCalls:[{id:'k',type:'function',function:{name:'search_course_knowledge',arguments:JSON.stringify(args)}}]}:{status:'success',text:'说明 [K1]'};}};
 const conversation=new production.AIConversation(service,()=>undefined,async()=>({runGraph}),()=>true,()=>({listCourses:async()=>courses,search:async(_q,id)=>{reads.push(id);return [{...hit,courseId:id,courseName:'高等数学（上）'}];}}));
 return conversation.send(testConfig(),text,'','s');}
 // The deterministic preflight and this scripted model's explicit refinement must both stay in upper.
 const result=await send('请讲高等数学（上）的导数',{query:'导数',courseId:'upper',courseName:'高等数学（上）'});assert.equal(result.status,'success');assert.deepEqual(reads,['upper','upper']);assert.equal(api.knowledgeCitations(result.text).length,1);
 const ambiguous=await send('比较高等数学与高等数学（上）的导数',{query:'导数',courseId:'upper'});assert.equal(api.knowledgeCitations(ambiguous.text).length,0);assert.deepEqual(reads,['upper','upper']);
});
for(const shared of [true,false])test('two exam turns retain '+(shared?'shared K1':'distinct K2')+' next-question evidence without exposing it in the question',async()=>{
 const old={...hit,id:'old',text:'平方与立方函数求导规则'};const next={...hit,id:'next',text:'仅用于下一题的立方函数规则'};
 const state={topic:'导数',foundation:'',currentPoint:'',summary:'',phase:'reviewing',coveredPoints:[],reviewPoints:[]};let turns=0;
 const service={cancel(){},async complete(_c,messages,tools){
  if(tools.length===1&&tools[0].function.name==='update_learning_progress')return {status:'tools',toolCalls:[{id:'p',type:'function',function:{name:'update_learning_progress',arguments:JSON.stringify(state)}}]};
  if(turns++===0)return {status:'success',text:'第一题反馈：正确，导数为2x [K1]。\n下一题：求x立方导数 [K'+(shared?'1':'2')+']。'};
  assert.match(messages[0].content,new RegExp(shared?'平方与立方函数求导规则':'仅用于下一题的立方函数规则'));
  return {status:'success',text:'第二题反馈：正确，导数为3x² [K1]。'};
 }};
 const conversation=new production.AIConversation(service,()=>({readTutoringState:async()=>JSON.stringify(state)}),async()=>({runGraph}),()=>true,()=>({search:async()=>[]}));
 conversation.restore([{role:'user',content:'请出题'},{role:'assistant',content:api.appendKnowledgeCitations('原题 [K1] [K2]',[old,next],'old',true)}]);
 const first=await conversation.send(testConfig(),'2x','','s',false,undefined,true,'exam');assert.equal(first.status,'success');
 assert.equal(api.knowledgeCitations(first.text).length,1);assert.deepEqual(api.deferredKnowledgeHits(first.text).map(h=>h.id),[shared?'old':'next']);
 assert.doesNotMatch(api.knowledgeReplyBody(first.text).split('下一题')[1],/knowledge:\/\/|\[K/);
 const second=await conversation.send(testConfig(),'3x²','','s',false,undefined,true,'exam');assert.equal(second.status,'success');assert.equal(api.knowledgeCitations(second.text)[0].chunkId,shared?'old':'next');
});
test('ordinary notebook provider is lazy, permission-gated, and a provider failure converges to a safe reply',async()=>{
 for(const permission of [true,false]){
  const config=testConfig();config.profiles[0].toolPermissions={query_learning_notebook:permission};let reads=0;
  const service={cancel(){},async complete(){return {status:'tools',toolCalls:[{id:'n',type:'function',function:{name:'query_learning_notebook',arguments:'{"folderId":0,"subject":""}'}}]};}};
  const conversation=new production.AIConversation(service,()=>{reads++;throw Error('private provider failure');},async()=>({runGraph}));
  const result=await conversation.send(config,'查错题','','s');assert.equal(result.status,'error');assert.equal(reads,permission?1:0);assert.equal(conversation.isBusy(),false);assert.doesNotMatch(result.text,/private provider failure/);
 }
});
