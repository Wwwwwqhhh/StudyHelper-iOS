import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {stripTypeScriptTypes} from 'node:module';
const source=(await Promise.all(['ChaoxingHomeworkService','ChaoxingWrongQuestionService'].map(async name=>(await readFile(new URL('../entry/src/main/ets/services/'+name+'.ets',import.meta.url),'utf8')).replace(/^import .*;\r?\n/gm,'')))).join('\n');
const api=await import('data:text/javascript;base64,'+Buffer.from(stripTypeScriptTypes(source,{mode:'transform'})).toString('base64'));
const root='https://mooc1.chaoxing.com';

test('wrong import filters course names from current timetable and blocks a prior term before details',async()=>{
 const h=harness();h.store.readImportScope=async()=>({term:'2026/1',titles:['物理'],bindings:[]});
 assert.deepEqual((await h.service.loadCourses()).courses,[]);
 const read=h.site.read;h.site.read=async(url,kind)=>{const p=await read(url,kind);if(kind==='works')p.term='数学(2025-2026-1)';return p};
 h.store.readImportScope=async()=>({term:'2026/1',titles:['数学'],bindings:[]});
 const result=await h.service.run('7',[course]);assert.equal(result.failed,1);assert.equal(h.saves.length,0);assert.equal(h.calls.some(x=>x.startsWith('detail:')),false);
});

test('stop returns without waiting for an in-flight detail and never stores that work',async()=>{
 const h=harness();let release,entered;const ready=new Promise(r=>entered=r);
 h.site.readWrong=()=>{entered();return new Promise(r=>release=r)};
 const running=h.service.run('7',[course]);await ready;h.service.cancel();
 const r=await Promise.race([running,new Promise((_,reject)=>setTimeout(()=>reject(Error('stop waited for detail')),150))]);
 assert.equal(r.cancelled,true);assert.equal(h.saves.length,0);release({graded:true,complete:true,questions:[],issues:[]});
 await new Promise(r=>setTimeout(r,0));assert.equal(h.saves.length,0);
});

test('finished import clears course selection and keeps previously committed works when next is cancelled',async()=>{
 const h=harness({items:[work('30'),work('31')]});const original=h.site.readWrong;
 h.site.readWrong=async url=>{if(new URL(url).searchParams.get('workId')==='31')h.service.cancel();return original(url)};
 const result=await h.service.run('7',[course]);assert.equal(result.cancelled,true);assert.equal(h.saves.length,1);
 const done=harness();await done.service.run('7',[course]);assert.deepEqual(done.remember.at(-1).ids,[]);
});

test('stop during title generation does not store the work or wait for model completion',async()=>{
 const h=harness();let release,entered;const ready=new Promise(r=>entered=r);
 const service=new api.ChaoxingWrongQuestionService(h.store,h.site,async()=> 'file:///temporary.png',async()=>{},()=>{entered();return new Promise(r=>release=r)});
 const run=service.run('7',[course]);await ready;service.cancel();
 const r=await run;assert.equal(r.cancelled,true);assert.equal(h.saves.length,0);release([]);
});

test('stop interrupts answer preparation and does not wait for temporary image cleanup',async()=>{
 const h=harness();let entered,release;const ready=new Promise(resolve=>entered=resolve);
 h.store.prepareAnswers=()=>{entered();return new Promise(resolve=>release=resolve)};
 h.store.cleanImages=()=>new Promise(()=>{});
 const run=h.service.run('7',[course]);await ready;h.service.cancel();
 let timer;
 try {
  const result=await Promise.race([run,new Promise((_,reject)=>timer=setTimeout(()=>reject(Error('stop waited for answer or image cleanup')),150))]);
  assert.equal(result.cancelled,true);assert.equal(h.saves.length,0);
  release();await new Promise(resolve=>setTimeout(resolve,0));assert.equal(h.saves.length,0);
 } finally {clearTimeout(timer);release();}
});

test('a late image after stop is cleaned and cannot create a receipt',async()=>{
 const h=harness();let release,entered;const ready=new Promise(r=>entered=r);const removed=[];
 const service=new api.ChaoxingWrongQuestionService(h.store,h.site,()=>{entered();return new Promise(r=>release=r)},async p=>removed.push(p),async q=>q);
 const run=service.run('7',[course]);await ready;service.cancel();assert.equal((await run).cancelled,true);
 release('file:///late-image.png');await new Promise(r=>setTimeout(r,0));assert.deepEqual(removed,['file:///late-image.png']);assert.equal(h.saves.length,0);
});
const course={title:'数学',key:'10:20',url:root+'/mycourse/stu?courseid=10&clazzid=20&cpi=7',status:''};
const work=(id,status='已批改')=>({title:'作业'+id,key:id,status,url:root+'/work/view?courseId=10&clazzId=20&workId='+id+'&cpi=7'});
const question=(id)=>({key:id,title:'旧标题',content:{text:'题目'+id,images:[root+'/stem.png']},answer:'参考答案：B\n教师批语：重算',answerImages:[root+'/answer.png'],initialAnswer:{text:'A',images:[root+'/my.png']},notes:''});
function harness({done=[],existing=[],items=[work('30')],pages,failDetail=false,switchAccount=false}={}){
 const calls=[],saves=[],downloads=[],titles=[],remember=[],cleanup=[];let account='7';
 const store={async prepareAnswers(){},async readImportScope(){return {term:'2026/1',titles:['数学'],bindings:[]}},async adoptLegacyChaoxingCourse(){},async isWorkRead(key){calls.push('ledger:'+key);return done.includes(key)},async hasSource(key){calls.push('question:'+key);return existing.includes(key)},async importChaoxingWork(name,ck,wk,inputs){saves.push({name,ck,wk,inputs});return {imported:inputs.length,folderId:inputs.length?1:null,sourceKeys:inputs.map(q=>q.sourceKey)}},async queueCleanup(paths){cleanup.push(...paths)},async cleanImages(remove){for(const path of cleanup.splice(0))await remove(path);return 0},async ackCleanup(){},async readSelectedCourses(a){return ['10:20','gone']},async saveSelectedCourses(a,ids){remember.push({a,ids})},async listPendingTitles(){return []},async updateTitle(){}};
 const site={async read(url,kind){calls.push(kind+':'+url);if(kind==='space')return {kind,account,next:root+'/visit/interaction'};if(kind==='courses')return {kind,account,items:[course],next:'',total:1};if(kind==='course')return {kind,next:root+'/work/list'};if(kind==='works')return {term:'数学(2026-2027-1)',...(pages?.[url]||{kind,items,next:'',total:items.length})};throw Error('unexpected')},async readWrong(url){calls.push('detail:'+url);if(failDetail)throw Error('网络中断');if(switchAccount)account='8';return {url,account:'7',course:'10',clazz:'20',work:new URL(url).searchParams.get('workId'),graded:true,complete:true,questions:items.find(w=>w.url===url)?.key==='31'?[]:[question('101')],issues:[]}},progress(){}};
 const service=new api.ChaoxingWrongQuestionService(store,site,async u=>{downloads.push(u);return 'file:///private/'+downloads.length+'.png'},async()=>{},async inputs=>{titles.push(inputs);return inputs.map(i=>({...i,title:'模型题意',titlePending:false}))});
 return {service,store,site,calls,saves,downloads,titles,remember};
}
test('completed works are filtered before opening details, images or title calls',async()=>{assert.equal(typeof api.ChaoxingWrongQuestionService,'function');const h=harness({done:['cx:7:10:20:30']});const r=await h.service.run('7',[course]);assert.equal(r.skipped,1);assert.equal(h.calls.filter(x=>x.startsWith('detail:')).length,0);assert.equal(h.downloads.length,0);assert.equal(h.titles.length,0);assert.equal(h.saves.length,0)});

test('detail timeout mentioning login state is not an authentication failure',async()=>{
 const h=harness();h.site.readWrong=async()=>{throw new api.HomeworkSiteError('timeout','页面未完整加载，请检查网络或登录状态');};
 const r=await h.service.run('7',[course]);assert.equal(r.needsLogin,false);assert.equal(r.failed,1);assert.equal(h.saves.length,0);
});
test('confirmed login failure stops further detail requests and explicitly requests login',async()=>{
 const h=harness({items:[work('30'),work('31')]});let requests=0;
 h.site.readWrong=async()=>{requests++;throw new api.HomeworkSiteError('login','登录或验证已失效');};
 const r=await h.service.run('7',[course,{...course,key:'11:21'}]);
 assert.equal(r.needsLogin,true);assert.equal(requests,1);assert.equal(r.failed,1);assert.equal(h.saves.length,0);
});
test('paged lists finish before detail reads; zero-error work is committed and all content preserved',async()=>{const h=harness({items:[work('30'),work('31')],pages:{[root+'/work/list']:{kind:'works',items:[work('30')],next:root+'/work/list?page=2',total:2},[root+'/work/list?page=2']:{kind:'works',items:[work('31')],next:'',total:2}}});const r=await h.service.run('7',[course]);assert.equal(r.failed,0);assert.equal(r.imported,1);assert.equal(h.saves.length,2);assert.equal(h.saves[1].inputs.length,0);const q=h.saves[0].inputs[0];assert.equal(q.sourceWork,'cx:7:10:20:30');assert.equal(q.initialAnswer.text,'A');assert.equal(q.initialAnswer.images.length,1);assert.equal(q.answerImages.length,1);assert.match(q.answer,/教师批语/);assert.equal(q.titlePending,false);assert.ok(h.calls.findIndex(x=>x.includes('page=2'))<h.calls.findIndex(x=>x.startsWith('detail:')))});
test('existing question deduplication happens before download/title; ungraded works skipped',async()=>{const h=harness({existing:['cx:7:10:20:30:101'],items:[work('30'),work('32','待批改'),work('33','未交')]});await h.service.run('7',[course]);assert.equal(h.downloads.length,0);assert.equal(h.titles.length,0);assert.equal(h.saves.length,1);assert.equal(h.calls.filter(x=>x.startsWith('detail:')).length,1)});
test('incomplete pagination and read failures never mark work complete',async()=>{const h=harness({pages:{[root+'/work/list']:{kind:'works',items:[work('30')],next:'',total:2}}});assert.equal((await h.service.run('7',[course])).failed,1);assert.equal(h.saves.length,0);assert.equal(h.calls.filter(x=>x.startsWith('detail:')).length,0);const f=harness({failDetail:true});assert.equal((await f.service.run('7',[course])).failed,1);assert.equal(f.saves.length,0)});
test('account switch aborts before persistence and cancellation stops subsequent requests',async()=>{const h=harness({switchAccount:true});const result=await h.service.run('7',[course]);assert.equal(result.cancelled,true);assert.equal(h.saves.length,0);const c=harness();c.service.cancel();assert.equal((await c.service.run('7',[course])).cancelled,true);assert.equal(c.calls.length,0)});
test('course discovery discards old saved selections and title retry never visits site',async()=>{const h=harness();const courses=await h.service.loadCourses();assert.equal(courses.account,'7');assert.deepEqual(courses.selected,[]);assert.deepEqual(h.remember.at(-1).ids,[]);const before=h.calls.length;h.store.listPendingTitles=async()=>[{id:'q',title:'后备',content:{text:'题干',images:[]},answer:'B',notes:'',sourceKey:'cx:7:10:20:30:101'}];const updates=[];h.store.updateTitle=async(id,title)=>updates.push({id,title});const r=await h.service.retryTitles();assert.equal(r.updated,1);assert.equal(h.calls.length,before);assert.deepEqual(updates,[{id:'q',title:'模型题意'}])});

test('a stopped collection does not persist its checked courses or erase completed-work receipts',async()=>{
 const h=harness({done:['cx:7:10:20:30'],items:[work('30'),work('31')]});
 const read=h.site.readWrong;h.site.readWrong=async url=>{h.service.cancel();return read(url)};
 const result=await h.service.run('7',[course]);
 assert.equal(result.skipped,1);assert.equal(result.cancelled,true);assert.ok(h.remember.every(row=>row.ids.length===0));
});
test('title failure preserves fallback title and retry flag while committing the complete work',async()=>{const h=harness();h.service.titles=async()=>{throw Error('API不可用')};const result=await h.service.run('7',[course]);assert.equal(result.failed,0);assert.equal(result.pendingTitles,1);assert.match(h.saves[0].inputs[0].title,/数学.*作业30.*第1题/);assert.equal(h.saves[0].inputs[0].titlePending,true)});
test('failed image/save cleans all copied content and never records a receipt',async()=>{const h=harness();const removed=[];h.service.remove=async path=>removed.push(path);h.store.importChaoxingWork=async()=>{throw Error('保存失败')};assert.equal((await h.service.run('7',[course])).failed,1);assert.equal(removed.length,3);assert.equal(h.saves.length,0)});
test('detail page total is validated across all pages and a missing page never commits',async()=>{const h=harness();let read=0;h.site.readWrong=async url=>({url,account:'7',course:'10',clazz:'20',work:'30',graded:true,complete:true,questions:[question(String(100+read++))],issues:[],count:1,total:3,next:read===1?root+'/work/view?workId=30&page=2':''});const result=await h.service.run('7',[course]);assert.equal(result.failed,1);assert.equal(h.saves.length,0);assert.equal(h.downloads.length,0)});
test('post-commit cleanup failure never removes images that were already persisted',async()=>{const h=harness();const reader=h.site.readWrong;h.site.readWrong=async url=>({...await reader(url),questions:[question('101'),question('102')]});const removed=[];h.service.remove=async path=>removed.push(path);h.store.importChaoxingWork=async(name,ck,wk,inputs)=>({imported:0,folderId:1,sourceKeys:[inputs[0].sourceKey]});let cleanupCalls=0;h.store.queueCleanup=async()=>{if(cleanupCalls++===0)throw Error('cleanup failure')};await h.service.run('7',[course]);assert.equal(removed.length,0)});
test('empty original answer is omitted so a valid wrong question still imports',async()=>{const h=harness();const original=h.site.readWrong;h.site.readWrong=async url=>{const page=await original(url);page.questions[0].initialAnswer={text:'',images:[]};return page};const persist=h.store.importChaoxingWork;h.store.importChaoxingWork=async(name,ck,wk,items)=>{assert.equal(items[0].initialAnswer,undefined);return persist(name,ck,wk,items)};assert.equal((await h.service.run('7',[course])).failed,0)});
test('observed completed status remains a candidate but grading is confirmed in detail; unknown status is explained',async()=>{const h=harness({items:[work('30','已完成'),work('31','Completed'),work('32','未知状态')]});const result=await h.service.run('7',[course]);assert.equal(h.calls.filter(x=>x.startsWith('detail:')).length,2);assert.equal(h.saves.length,2);assert.equal(result.skipped,1);assert.match(result.messages.join(';'),/未知状态/)});

test('verified uid adopts the course-specific legacy cpi before any list, source lookup, download or title request',async()=>{
 const h=harness({existing:['cx:7001:10:20:30:101']});
 const linked={...course,url:course.url.replace('cpi=7','cpi=901')};
 const read=h.site.read;h.site.read=async(url,kind)=>{const page=await read(url,kind);if(kind==='space'||kind==='courses')page.account='7001';return page};
 const readWrong=h.site.readWrong;h.site.readWrong=async url=>({...await readWrong(url),account:'7001'});
 const bindings=[];h.store.adoptLegacyChaoxingCourse=async(next,prior)=>{bindings.push({next,prior});h.calls.push('adopt')};
 const result=await h.service.run('7001',[linked]);
 assert.equal(result.failed,0);assert.deepEqual(bindings,[{next:'cx:7001:10:20',prior:'cx:901:10:20'}]);
 const index=h.calls.indexOf('adopt');assert.ok(index>h.calls.findIndex(call=>call.startsWith('courses:')));assert.ok(index<h.calls.findIndex(call=>call.startsWith('course:')));assert.ok(index<h.calls.findIndex(call=>call.startsWith('question:')));
 assert.equal(h.downloads.length,0);assert.equal(h.titles.length,0);
});
test('legacy adoption is skipped for identical account identity or a missing numeric cpi',async()=>{
 for(const linked of [course,{...course,url:course.url.replace('&cpi=7','')},{...course,url:course.url.replace('cpi=7','cpi=invalid')}] ){
  const h=harness();let calls=0;h.store.adoptLegacyChaoxingCourse=async()=>{calls++};await h.service.run('7',[linked]);assert.equal(calls,0);
 }
});
