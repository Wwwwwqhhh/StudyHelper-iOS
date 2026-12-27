import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {stripTypeScriptTypes} from 'node:module';

// Compile the actual screen's non-UI methods. These tests execute shipped control flow,
// with deferred platform I/O; no mirrored import implementation or ArkUI simulation.
const source=(await readFile(new URL('../entry/src/main/ets/screens/KnowledgeLibraryScreen.ets',import.meta.url),'utf8')).replace(/\r\n/g,'\n');
const methods=source.slice(source.indexOf('  private async reload('),source.indexOf('  private back('))+
  source.slice(source.indexOf('  private visualPages('),source.indexOf('  @Builder\n  header('));
const compiled=stripTypeScriptTypes(`export function create(deps){
 const {pickKnowledgeFiles,saveKnowledgeFile,removeKnowledgeFile,decodeKnowledgeText,readKnowledgeFile,finishKnowledgeFile}=deps;
 const currentPlatform=()=> 'android';
 const knowledgeFormat=name=>name.split('.').pop().toLowerCase();
 const isKnowledgeVisual=format=>['pdf','ppt','pptx','png','jpg','jpeg','webp'].includes(format);
 return new class {
 constructor(){Object.assign(this,{context:{filesDir:'/private'},store:deps.store,alive:true,generation:0,viewGeneration:0,busy:false,statuses:[],documents:[],courses:[],courseId:'course',courseName:'课程',parseBase64:'',viewing:false,notice:''});}
 ${methods}
 };}`,{mode:'transform'});
const {create}=await import('data:text/javascript;base64,'+Buffer.from(compiled).toString('base64'));
const searchSource=(await readFile(new URL('../entry/src/main/ets/services/KnowledgeSearch.ets',import.meta.url),'utf8'))
 .replace(/^import[^\n]+\r?\n/gm,'');
const {splitKnowledgeDocument}=await import('data:text/javascript;base64,'+Buffer.from(stripTypeScriptTypes(searchSource,{mode:'transform'})).toString('base64'));
const deferred=()=>{let resolve,reject;const promise=new Promise((a,b)=>{resolve=a;reject=b;});return {promise,resolve,reject};};
const tick=()=>new Promise(resolve=>setImmediate(resolve));
function environment(overrides={}){
 const published=[],removed=[];
 const deps={
  store:{listCourses:async()=>[],listDocuments:async()=>[],importDocument:async(input,cancelled)=>{if(cancelled())throw new Error('cancelled');published.push(input);},getDocument:async()=>undefined},
  pickKnowledgeFiles:async()=>[{name:'new.pdf',base64:'NEW'}],saveKnowledgeFile:async(_context,file)=>'/private/knowledge-files/'+file.name,
  removeKnowledgeFile:async path=>{removed.push(path);},finishKnowledgeFile:async()=>{},decodeKnowledgeText:value=>value,readKnowledgeFile:async path=>path,
  ...overrides
 };
 return {screen:create(deps),published,removed,deps};
}
test('late old save after cancel and new import cannot replace new parser, status or busy flag',async()=>{
 const oldSave=deferred();let picks=0;
 const env=environment({pickKnowledgeFiles:async()=>[{name:++picks===1?'old.pdf':'new.pdf',base64:picks===1?'OLD':'NEW'}],
  saveKnowledgeFile:async(_context,file)=>file.name==='old.pdf'?oldSave.promise:'/private/knowledge-files/new.pdf'});
 const oldRun=env.screen.importFiles();await tick();env.screen.cancel();
 const newRun=env.screen.importFiles();await tick();
 assert.equal(env.screen.parseBase64,'NEW');assert.equal(env.screen.busy,true);
 oldSave.resolve('/private/knowledge-files/old.pdf');await tick();
 assert.equal(env.screen.parseBase64,'NEW');assert.equal(env.screen.statuses[0].title,'new.pdf');assert.equal(env.screen.statuses[0].status,'处理中');assert.equal(env.screen.busy,true);
 env.screen.parsed([{page:1,text:'新资料'}],'');await Promise.all([oldRun,newRun]);
 assert.equal(env.published.length,1);assert.equal(env.published[0].title,'new.pdf');
 assert.deepEqual(env.removed,['/private/knowledge-files/old.pdf']);assert.equal(env.screen.statuses[0].status,'可使用');
});
test('cancel during old parser leaves new parser intact and replaces no old document on failure',async()=>{
 const env=environment();const old=env.screen.importFiles({id:'original',courseId:'course',courseName:'课程'});await tick();
 env.screen.cancel();const next=env.screen.importFiles();await tick();
 assert.equal(env.screen.parseBase64,'NEW');env.screen.parsed([],'扫描件无文字');await Promise.all([old,next]);
 assert.equal(env.published.length,0);assert.match(env.screen.statuses[0].status,/扫描件无文字/);assert.equal(env.screen.busy,false);
});
test('late original file reads and citation lookups do not overwrite a newly opened document',async()=>{
 const read=deferred();const lookup=deferred();
 const env=environment({readKnowledgeFile:async(path)=>path==='old'?read.promise:'NEW'});
 const doc=(title,path)=>({title,format:'pdf',text:title,pages:[{page:1,text:title}],filePath:path});
 const old=env.screen.openDocument(doc('旧资料','old'));await env.screen.openDocument(doc('新资料','new'));
 read.resolve('OLD');await old;assert.equal(env.screen.viewBase64,'NEW');assert.equal(env.screen.viewTitle,'新资料');
 env.deps.store.getDocument=async()=>lookup.promise;
 const citation=env.screen.openCitation({documentId:'old',revisionId:'1',title:'旧引用',excerpt:'旧摘录'});
 await env.screen.openDocument(doc('另一份','new'));lookup.resolve(doc('旧资料','old'));await citation;
 assert.equal(env.screen.viewTitle,'另一份');assert.equal(env.screen.viewBase64,'NEW');
});
test('late reload cannot publish old lists after cancellation starts another operation',async()=>{
 const courses=deferred();const env=environment();env.deps.store.listCourses=()=>courses.promise;
 const old=env.screen.reload();env.screen.cancel();const run=env.screen.importFiles();await tick();env.screen.courses=[{id:'new',name:'新课程'}];
 courses.resolve([{id:'old',name:'旧课程'}]);await old;assert.equal(env.screen.courses[0].id,'new');
 env.screen.parsed([{page:1,text:'资料'}],'');await run;
});
test('cancel after first batch commit refreshes committed files and marks only unfinished rows cancelled',async()=>{
 const env=environment({pickKnowledgeFiles:async()=>[{name:'complete.txt',base64:'完成资料'},{name:'pending.pdf',base64:'PDF'}]});
 env.deps.store.listDocuments=async()=>env.published.map((input,index)=>({...input,id:String(index)}));
 const run=env.screen.importFiles();await tick();
 assert.equal(env.published.length,1);env.screen.cancel();await run;await tick();
 assert.equal(env.screen.documents.length,1);assert.equal(env.screen.documents[0].title,'complete.txt');
 assert.equal(env.screen.statuses[0].status,'可使用');assert.equal(env.screen.statuses[1].status,'已取消，可重新导入');
});
test('citation initially shows only a bounded excerpt, full text requires explicit expansion',async()=>{
 const env=environment();const text='# TCP\n'+'TCP提供可靠传输。'.repeat(80);
 const doc={title:'网络讲义',text,format:'md',pages:[],revisionId:'v1'};
 env.deps.store.getDocument=async()=>doc;
 await env.screen.openCitation({documentId:'network',revisionId:'v1',title:doc.title,heading:'TCP',excerpt:text});
 assert.equal(env.screen.viewText,'');assert.equal(env.screen.viewContextMode,true);
 assert.ok(env.screen.viewExcerpt.length<=321);assert.ok(env.screen.viewExcerpt.endsWith('…'));
 await env.screen.showFullDocument();
 assert.equal(env.screen.viewText,text);assert.equal(env.screen.viewContextMode,false);
});

test('citation preserves splitter LF excerpt while explicit full text preserves CRLF original',async()=>{
 const original='普通TXT讲义\r\n第一段说明流量控制。\r\n第二段说明接收窗口。';
 const chunks=splitKnowledgeDocument(original);
 const env=environment();const doc={title:'Windows讲义.txt',text:original,format:'txt',pages:[],revisionId:'v1'};
 env.deps.store.getDocument=async()=>doc;
 await env.screen.openCitation({documentId:'txt',revisionId:'v1',title:doc.title,heading:chunks[0].heading,excerpt:chunks[0].text});
 assert.equal(env.screen.viewExcerpt,chunks[0].text);assert.equal(env.screen.viewText,'');
 await env.screen.showFullDocument();assert.equal(env.screen.viewText,original);assert.equal(doc.text,original);
});

test('PDF citation defers reading original until expansion and opens the cited page',async()=>{
 let reads=0;const env=environment({readKnowledgeFile:async()=>{reads++;return 'PDF';}});
 const doc={title:'讲义.pdf',format:'pdf',text:'完整正文',pages:[{page:1,text:'第一页'},{page:2,text:'第二页'}],filePath:'file',revisionId:'v1'};
 env.deps.store.getDocument=async()=>doc;
 await env.screen.openCitation({documentId:'pdf',revisionId:'v1',title:doc.title,page:2,excerpt:'第二页命中'});
 assert.equal(reads,0);assert.equal(env.screen.viewBase64,'');assert.equal(env.screen.viewText,'');
 await env.screen.showFullDocument();
 assert.equal(reads,1);assert.equal(env.screen.viewBase64,'PDF');assert.equal(env.screen.viewPage,2);
});

test('deleted citation clears previous full-document action and retains saved excerpt',async()=>{
 const env=environment();const doc={title:'在库资料',format:'txt',text:'原文',pages:[],revisionId:'v1'};
 env.deps.store.getDocument=async()=>doc;
 await env.screen.openCitation({documentId:'old',revisionId:'v1',title:doc.title,excerpt:'摘录'});
 env.deps.store.getDocument=async()=>undefined;
 await env.screen.openCitation({documentId:'deleted',revisionId:'v0',title:'已删除',excerpt:'历史摘录'.repeat(100)});
 assert.equal(env.screen.viewContextMode,false);assert.equal(env.screen.viewExcerpt,'历史摘录'.repeat(100));
 await env.screen.showFullDocument();assert.equal(env.screen.viewText,'');assert.equal(env.screen.viewTitle,'已删除');
});
