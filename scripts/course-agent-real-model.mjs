// Opt-in real-provider verification. Credential input stays in an ignored local file.
import { readFile, writeFile } from 'node:fs/promises';
import { createRequire } from 'node:module';
import { join } from 'node:path';
import { api } from './course-agent-test-api.mjs';

const credentialPath = process.env.STUDYHELPER_TEST_CREDENTIAL_FILE || '.local/course-agent-credential.json';
const credential = JSON.parse(await readFile(credentialPath,'utf8'));
if (!/^https:\/\//.test(credential.baseUrl) || !credential.apiKey) throw Error('A configured HTTPS test connection is required');
const response=await fetch(credential.baseUrl+'/models',{headers:{Authorization:'Bearer '+credential.apiKey},signal:AbortSignal.timeout(30000)});
if(!response.ok)throw Error('Model discovery failed: HTTP '+response.status);
const listed=await response.json(), models=(listed.data||[]).map(item=>item.id);
const model=process.env.STUDYHELPER_TEST_MODEL || models.find(id=>id==='qwen3.8-flash') || models.find(id=>id==='qwen3.5-flash');
if(!model||!models.includes(model))throw Error('Set STUDYHELPER_TEST_MODEL to an available model ID');
await writeFile('.local/course-agent-test-model.json',JSON.stringify({model}));
const config={schemaVersion:1,activeProfile:'verification',connectTimeoutMs:30000,readTimeoutMs:180000,
  profiles:[{id:'verification',displayName:model,provider:'custom',protocol:'openai-chat-completions',
    baseUrl:credential.baseUrl,model,credentialId:'verification',supportsAudioInput:false,supportsToolCalling:true,enableThinking:false}]};
const counts={requests:0,tools:[]};
const diagnostics=[];
const service=new api.OpenAIChatService({async send(request){
  counts.requests++;
  const sent=JSON.parse(request.body);
  const last=sent.messages?.at(-1);
  if(last?.role==='tool')diagnostics.push({kind:'local-feedback',call:last.tool_call_id,result:JSON.parse(last.content)});
  const result=await fetch(request.url,{method:'POST',headers:{Authorization:'Bearer '+request.apiKey,'Content-Type':'application/json'},
    body:request.body,signal:AbortSignal.timeout(request.readTimeoutMs)});
  const body=await result.text();
  if(result.ok){try{const call=JSON.parse(body).choices?.[0]?.message?.tool_calls?.[0];if(call){counts.tools.push(call.function.name);
    if(call.function.name==='validate_schedule_candidate')diagnostics.push({kind:'anonymous-candidate',call:call.id,value:JSON.parse(call.function.arguments)});}}catch{}}
  return{statusCode:result.status,body};
},cancel(){}},{getKey(){return credential.apiKey}});
const conversation=new api.AIConversation(service);
const navigation=await conversation.send(config,'帮我导入课表','');
console.log(JSON.stringify({model,navigation:navigation.status,tool:navigation.toolCalls?.[0]?.function.name}));
if(navigation.status!=='tools')throw Error('Real model did not propose the navigation tool');
conversation.restore([{role:'user',content:'帮我导入课表'},
  {role:'assistant',content:'',tool_calls:navigation.toolCalls},
  {role:'tool',tool_call_id:navigation.toolCalls[0].id,content:JSON.stringify({state:'saved',result:'匿名课表已保存到本机'})},
  {role:'assistant',content:'匿名课表已保存到本机'}]);
const repeated=await conversation.send(config,'帮我导入课表','');
console.log(JSON.stringify({model,repeatedImport:repeated.status,tool:repeated.toolCalls?.[0]?.function.name}));
if(repeated.status!=='tools')throw Error('Real model did not propose a new navigation action after an earlier saved import');
const require=createRequire(import.meta.url);
let playwright;try{playwright=require('playwright')}catch{playwright=require(join(process.env.STUDYHELPER_TEST_NODE_MODULES||
  join(process.env.USERPROFILE,'.cache/codex-runtimes/codex-primary-runtime/dependencies/node/node_modules'),'playwright'))}
const browser=await playwright.chromium.launch({channel:'msedge',headless:true});
const files=(process.env.STUDYHELPER_REAL_FIXTURES||'generic-table.html,generic-list.html').split(',');
const expected=JSON.parse(await readFile(new URL('./fixtures/course-import/generic-expected.json',import.meta.url),'utf8'));
const results=[];
const fixtureBase=process.env.STUDYHELPER_REAL_FIXTURE_BASE_URL || 'http://127.0.0.1:18765';
try{
  for(const file of files){
    const page=await browser.newPage({viewport:{width:440,height:900}});
    await page.goto(fixtureBase+'/'+file);
    await page.addScriptTag({path:join(process.cwd(),'entry/src/main/resources/rawfile/course-import/observe.js')});
    const raw=await page.evaluate(()=>window.__studyHelperCaptureCoursePage('read-real-model'));
    const snapshot=api.parseCoursePageSnapshot(raw,'read-real-model',new URL(fixtureBase).origin);
    const before=counts.requests, started=Date.now();
    const outcome=await new api.CourseAgentService(service).recognize(config,snapshot,()=>{});
    const actual=(outcome.draft?.entries||[]).map(item=>({title:item.title.replace(/^【调】\s*/,''),teacher:item.teacher,location:item.location,
      weekday:item.weekday,startSection:item.startSection,endSection:item.endSection,weeks:item.weeks}));
    const wanted=(expected[file]||[]).flatMap(item=>api.parseCourseSections(item.sections).map(range=>({
      title:item.title,teacher:item.teacher,location:item.location,weekday:Number(item.weekday),startSection:range.start,endSection:range.end,
      weeks:api.parseCourseWeeks(item.weeks)})));
    const order=list=>list.map(item=>JSON.stringify(item)).sort();
    const exact=JSON.stringify(order(actual))===JSON.stringify(order(wanted));
    const result={file,status:outcome.status,exact,arrangements:actual.length,requests:counts.requests-before,
      elapsedMs:Date.now()-started,reason:outcome.status==='error'?outcome.text:undefined};
    results.push(result);console.log(JSON.stringify(result));await page.close();
  }
}finally{
  await browser.close();
  await writeFile('.local/course-agent-real-model-results.json',JSON.stringify({model,results,counts},null,2));
  await writeFile('.local/course-agent-real-model-diagnostics.json',JSON.stringify(diagnostics,null,2));
}
if(results.some(item=>item.status!=='success'||!item.exact))process.exitCode=1;
