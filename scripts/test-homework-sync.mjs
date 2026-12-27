import assert from 'node:assert/strict';
import test from 'node:test';
import {readFile} from 'node:fs/promises';
import {stripTypeScriptTypes} from 'node:module';
import {DatabaseSync} from 'node:sqlite';
import vm from 'node:vm';
import {runHomeworkGraph} from '../tools/agent-runtime/src/homework-graph.mjs';
import {runHomeworkAgent} from '../tools/agent-runtime/src/homework-agent.mjs';

let source='';
for(const path of ['models/StudyModels.ets','models/StudyPersistenceModels.ets','models/CourseImportModels.ets',
  'services/CourseTimetableService.ets','services/CourseScheduleDate.ets','services/StudyDatabaseAccess.ets',
  'services/WrongQuestionAnalysisService.ets','services/CourseScheduleStore.ets','services/WrongQuestionStore.ets','services/StudyRepository.ets','services/ChaoxingHomeworkService.ets','services/HomeworkPresentation.ets','services/HomeworkReminderPlan.ets']) {
  source+=(await readFile(new URL('../entry/src/main/ets/'+path,import.meta.url),'utf8')).replace(/^import .*;\r?\n/gm,'')+'\n';
}
const prefix=`import {runHomeworkGraph} from ${JSON.stringify(new URL('../tools/agent-runtime/src/homework-graph.mjs',import.meta.url).href)};
import {runHomeworkAgent} from ${JSON.stringify(new URL('../tools/agent-runtime/src/homework-agent.mjs',import.meta.url).href)};
const loadAgentGraph=async()=>({runHomeworkGraph,runHomeworkAgent});\n`;
const api=await import('data:text/javascript;base64,'+Buffer.from(prefix+stripTypeScriptTypes(source,{mode:'transform'})).toString('base64'));

test('deadline rules are applied to every pending assignment and equivalent day/hour rules send once',()=>{
 const now=Date.parse('2026-12-30T20:00:00+08:00');
 const deadline=Date.parse('2027-01-01T20:00:00+08:00');
 const task={id:'task-a',title:'计算机网络作业',course:'计网',deadline:'2027-01-01 20:00',done:false};
 const imported={...task,id:'task-b',deadline:'01-01 20:00',lastSyncedAt:now};
 const tasks=[task,imported,{...task,id:'graded',status:'awaiting_review'},
  {...task,id:'done',done:true},{...task,id:'unknown',deadline:'未设置截止时间'},
  {...task,id:'expired',deadline:'2026-12-30 19:59'}];
 const rules=[{amount:1,unit:'day'},{amount:24,unit:'hour'},{amount:3,unit:'hour'},
  {amount:3,unit:'day'},{amount:0,unit:'hour'},{amount:1.5,unit:'hour'}];
 const reminders=api.planHomeworkReminders(tasks,{enabled:true,rules},now);
 assert.deepEqual(reminders.map(({at})=>at),[deadline-86400000,deadline-86400000,deadline-10800000,deadline-10800000]);
 assert.equal(new Set(reminders.map(({id})=>id)).size,4);
 assert.ok(reminders.every(({body})=>body.includes(task.title)));
 assert.deepEqual(api.planHomeworkReminders(tasks,{enabled:false,rules},now),[]);
 assert.equal(api.planHomeworkReminders([{...task,status:'completed'}],{enabled:true,rules},now).length,0);
 assert.equal(api.planHomeworkReminders([task],{enabled:true,rules},now,true).length,3);
 const changed=api.planHomeworkReminders([{...task,deadline:'2027-01-02 20:00'}],{enabled:true,rules},now);
 assert.notEqual(changed.find(event=>event.id.endsWith('/24')).id,reminders[0].id);
});

test('Harmony system queue keeps unchanged reminders, assigns distinct notice IDs and cancels removed rules', async()=>{
 const module=await readFile(new URL('../entry/src/main/ets/services/HarmonyHomeworkReminders.js',import.meta.url),'utf8');
 const data=new Map(), added=[], cancelled=[];
 const store={async get(key,fallback){return data.get(key)??fallback},async put(key,value){data.set(key,value)},async flush(){}};
 const replace=vm.runInNewContext(module.replace(/^import .+;\r?\n/gm,'').replace(/export /g,'')+
  '\nreplaceHarmonyHomeworkReminders',{
   preferences:{getPreferences:async()=>store},
   notificationManager:{isNotificationEnabled:async()=>true,getSlots:async()=>[{type:1}],SlotType:{SERVICE_INFORMATION:1}},
   reminderAgentManager:{ReminderType:{REMINDER_TYPE_TIMER:0},
    async publishReminder(request){added.push(request);return added.length},
    async cancelReminder(id){cancelled.push(id)}}
  });
 const context={applicationInfo:{name:'com.hdukk.studyhelper'}};
 const common={at:Date.now()+3600000,deadline:Date.now()+7200000,title:'作业截止提醒'};
 const a={...common,id:'a',body:'作业 A'}, b={...common,id:'b',body:'作业 B'};
 await replace(context,JSON.stringify([a,b]));
 await replace(context,JSON.stringify([a,b]));
 assert.equal(added.length,2);
 assert.notEqual(added[0].notificationId,added[1].notificationId);
 await replace(context,JSON.stringify([b]));
 assert.deepEqual(cancelled,[1]);
 await replace(context,'[]');
 assert.deepEqual(cancelled,[1,2]);
});
test('the actual generated page script extracts numeric source identity from course links',()=>{
 const anchor={innerText:'课程A',href:'https://mooc1.chaoxing.com/mooc-ans/visit/stucoursemiddle?courseid=10&clazzid=20&cpi=7'};
 const document={getElementById:()=>null,querySelector:()=>null,
  querySelectorAll:s=>s==='[id^="course_"]'?[{querySelector:()=>anchor}]:[],
  createElement(){let u;return {set href(v){u=new URL(v)},get href(){return u.href},get protocol(){return u.protocol},get hostname(){return u.hostname}}}};
 const page=JSON.parse(vm.runInNewContext(api.HOMEWORK_PAGE_SCRIPT,{document,location:{href:'https://mooc1.chaoxing.com/visit/interaction',pathname:'/visit/interaction'}}));
 assert.equal(page.kind,'courses');assert.equal(page.account,'7');assert.equal(page.items[0].key,'10:20');
});
test('pending detail uses the info header time range even without the graded rightBord class',()=>{
 const head={querySelector:()=>null,querySelectorAll:s=>s==='.infoHead p em'?[{innerText:'10-08 19:36'},{innerText:'12-31 23:59'}]:[]};
 const title={innerText:'匿名作业',parentElement:head};
 const document={getElementById:()=>null,querySelector:s=>s==='.mark_title'?title:null,querySelectorAll:()=>[]};
 const page=JSON.parse(vm.runInNewContext(api.HOMEWORK_PAGE_SCRIPT,{document,location:{href:'https://mooc1.chaoxing.com/mooc-ans/mooc2/work/dowork',pathname:'/mooc-ans/mooc2/work/dowork'}}));
 assert.equal(page.deadline,'12-31 23:59');assert.equal(page.published,'10-08 19:36');assert.equal(page.score,'');
});
function port(db){return {async execute(s,a){db.prepare(s).run(...a)},async query(s,a){return db.prepare(s).all(...a)},async begin(){db.exec('BEGIN')},async commit(){db.exec('COMMIT')},async rollback(){db.exec('ROLLBACK')}}}
async function harness(){const db=new DatabaseSync(':memory:');const r=new api.StudyRepository(port(db));await r.initialize([]);
  db.exec("INSERT INTO current_schedule VALUES(1,'schedule-1','test','fixture','2026 / 1','2026-09-14',1)");
  db.exec("INSERT INTO schedule_entries VALUES('a','课程A','','',1,1,2,'[1,2]','','',''),('b','课程B','','',3,1,2,'[1,2]','','','')");
  return {db,r};}
function task(id='1',course='课程A',status='pending'){return {id:'cx:7:10:20:'+id,title:'作业'+id,course,deadline:'10-17 22:30',published:'',status,done:status==='completed',score:status==='completed'?0:undefined,source:'7:10:20',lastSyncedAt:100};}
test('v4 migration preserves old tasks and rollback leaves the old version',async()=>{
  for(const fail of [false,true]){
    const db=new DatabaseSync(':memory:');db.exec("CREATE TABLE tasks(id TEXT PRIMARY KEY,title TEXT,course TEXT,deadline TEXT,done INTEGER,created_at INTEGER,updated_at INTEGER); INSERT INTO tasks VALUES('old','旧作业','旧课程','原始时间',1,1,2);PRAGMA user_version=4");
    const p=port(db);const execute=p.execute;p.execute=async(s,a)=>{if(fail&&s.includes('ADD COLUMN score'))throw Error('injected');return execute(s,a)};
    const r=new api.StudyRepository(p);
    if(fail){await assert.rejects(r.initialize([]));assert.equal(db.prepare('PRAGMA user_version').get().user_version,4);assert.equal(db.prepare('select * from tasks').get().done,1);}
    else {await r.initialize([]);const [t]=await r.listTasks();assert.equal(t.status,'awaiting_review');assert.equal(t.deadline,'原始时间');assert.equal(t.score,undefined);await r.initialize([]);assert.equal((await r.listTasks()).length,1);}
    db.close();
  }
});
test('course commit is atomic, idempotent, preserves creation time and rejects changed schedules',async()=>{
  const {db,r}=await harness();const a=task();
  await r.saveHomeworkCourse('7','2026 / 1','课程A','10:20','schedule-1','commit-1',[a]);
  const created=db.prepare('select created_at from tasks').get().created_at;
  a.title='新名称';await r.saveHomeworkCourse('7','2026 / 1','课程A','10:20','schedule-1','commit-2',[a]);
  assert.equal(db.prepare('select created_at from tasks').get().created_at,created);
  await r.saveHomeworkCourse('7','2026 / 1','课程A','10:20','schedule-1','commit-2',[task('2')]);assert.equal((await r.listTasks()).length,1);
  await assert.rejects(r.saveHomeworkCourse('7','2026 / 1','课程A','10:20','schedule-1','bad',[task('2'),task('3','错误课程')]));
  assert.equal((await r.listTasks()).length,1);
  db.exec("UPDATE current_schedule SET import_id='changed'");await assert.rejects(r.saveHomeworkCourse('7','2026 / 1','课程A','10:20','schedule-1','stale',[a]));db.close();
});
test('imported fields are read-only while platform updates and delete/reimport retain stable identity',async()=>{
 const {db,r}=await harness();await r.saveHomeworkCourse('7','2026 / 1','课程A','10:20','schedule-1','1',[task('1','课程A','completed')]);
 const [t]=await r.listTasks();t.title='本地修改';t.course='错误课程';t.status='pending';t.score=99;t.deadline='本地日期';await assert.rejects(r.updateTask(t),/read-only/);
 let [read]=await r.listTasks();assert.equal(read.title,'作业1');assert.equal(read.course,'课程A');assert.equal(read.status,'completed');assert.equal(read.score,0);assert.equal(read.lastSyncedAt,100);
 await r.saveHomeworkCourse('7','2026 / 1','课程A','10:20','schedule-1','2',[task()]);[read]=await r.listTasks();assert.equal(read.title,'作业1');assert.equal(read.score,undefined);assert.equal(read.status,'pending');
 await r.deleteTask(read.id);await r.saveHomeworkCourse('7','2026 / 1','课程A','10:20','schedule-1','3',[task()]);assert.equal((await r.listTasks()).length,1);db.close();
});
test('three platform states, explicit intent and domain boundaries',()=>{
 assert.equal(api.homeworkStatus('未交'),'pending');assert.equal(api.homeworkStatus('待批阅'),'awaiting_review');assert.equal(api.homeworkStatus('已完成'),'completed');assert.throws(()=>api.homeworkStatus('互评待办'));
 assert.equal(api.homeworkStatus('To be Submitted'),'pending');assert.equal(api.homeworkStatus('To be marked'),'awaiting_review');assert.equal(api.homeworkStatus('Completed'),'completed');
 assert.ok(api.isHomeworkSyncIntent('同步本学期学习通作业'));for(const t of ['如何同步学习通作业','不要同步学习通作业','学习通有哪些作业？'])assert.equal(api.isHomeworkSyncIntent(t),false);
 for(const u of ['https://chaoxing.com.evil.test/','http://i.mooc.chaoxing.com/','https://chaoxing.com@evil.test/'])assert.equal(api.homeworkSiteUrl(u),false);
});
test('graph saves successful courses, continues on failure, and stops before save on cancellation',async()=>{
 const calls=[];let cancelled=false;
 let result=JSON.parse(await runHomeworkGraph(JSON.stringify({runId:'r',courses:[{title:'a'},{title:'b'}]}),{isCancelled:()=>cancelled,async execute(name,args){const v=JSON.parse(args);calls.push(name+':'+(v.title||v.course));if(name==='read_course'&&v.title==='b')throw Error('network');return JSON.stringify({status:'ok',course:v.title,message:'saved'});}}));
 assert.equal(result.results[0].status,'ok');assert.equal(result.results[1].status,'error');assert.equal(calls.filter(c=>c.startsWith('save')).length,1);
 result=JSON.parse(await runHomeworkGraph(JSON.stringify({runId:'r',courses:[{title:'a'}]}),{isCancelled:()=>cancelled,async execute(){cancelled=true;return '{"status":"ok"}'}}));assert.equal(result.cancelled,true);assert.equal(result.results.length,0);
});
test('native service links only schedule courses, imports actual total score, and retains failed course data',async()=>{
 const {db,r}=await harness();await r.addTask({id:'manual',title:'个人作业',course:'课程B',deadline:'保留',done:false});
 const page=(kind,extra={})=>({kind,account:'',next:'',title:'',term:'',items:[],total:-1,score:'',published:'',deadline:'',...extra});
 const courses=[{title:'课程A',key:'10:20',url:'https://mooc1.chaoxing.com/course-a'},{title:'课程B',key:'11:21',url:'https://mooc1.chaoxing.com/course-b'},{title:'历史课程',key:'12:22',url:'https://mooc1.chaoxing.com/history'}];
 const requested=[];const service=new api.ChaoxingHomeworkService(r,{
  progress(){},async choose(title,items){return items.find(i=>i.title===title)},
  async read(url,kind){requested.push(url);
   if(kind==='space')return page(kind,{next:'https://mooc1.chaoxing.com/courses'});
   if(kind==='courses')return page(kind,{account:'7',items:courses});
   if(kind==='course')return page(kind,{next:url+'/list'});
   if(kind==='works')return page(kind,{total:1,items:[{title:'作业',key:'1',status:'已完成',url:url+'/detail'}]});
   return page('detail',{score:url.includes('course-a')?'87分':'',deadline:'10-17 22:30'});
  }});
 const result=await service.run();assert.equal(result.results[0].status,'ok');assert.equal(result.results[1].status,'error');
 const tasks=await r.listTasks();assert.equal(tasks.find(t=>t.source).score,87);assert.equal(tasks.find(t=>t.id==='manual').deadline,'保留');assert.ok(!requested.some(u=>u.includes('history')));db.close();
});
for(const mode of ['account changed','wrong semester'])test('native sync refuses a stale source: '+mode,async()=>{
 const {db,r}=await harness();let switched=false;
 const page=(kind,extra={})=>({kind,account:'',next:'',title:'',term:'',items:[],total:-1,score:'',published:'',deadline:'',...extra});
 const courses=['A','B'].map((x,i)=>({title:'课程'+x,key:(10+i)+':'+(20+i),url:'https://mooc1.chaoxing.com/course-'+x}));
 const service=new api.ChaoxingHomeworkService(r,{progress(){},async choose(title,items){return items[0]},async read(url,kind){
  if(kind==='space')return page(kind,{next:'https://mooc1.chaoxing.com/courses'});
  if(kind==='courses')return page(kind,{account:switched?'8':'7',items:courses});
  if(kind==='course')return page(kind,{next:url+'/list'});
  if(kind==='works')return page(kind,{term:mode==='wrong semester'?'(2025-2026-1)':'(2026-2027-1)',total:1,items:[{title:'匿名作业',key:'1',status:'Completed',url:url+'/detail'}]});
  switched=mode==='account changed';return page('detail',{score:'0',deadline:'12-31 23:59'});
 }});
 const result=await service.run();assert.ok(result.results.every(x=>x.status==='error'));assert.equal((await r.listTasks()).length,0);assert.equal(db.prepare('select count(*) n from homework_receipts').get().n,0);db.close();
});
test('retry updates the same sync reply without duplicating or changing other conversations',async()=>{
 const {db,r}=await harness();const a=await r.createSession('demo','',[]),b=await r.createSession('demo','',[]);
 await r.appendUserMessage(a.session.id,{id:1,role:'user',text:'同步作业',createdAt:1});
 await r.completeTurn(a.session.id,1,{id:2,role:'assistant',text:'部分成功',createdAt:2},true,0,false);
 await r.updateHomeworkReply(a.session.id,1,'重试后的最新结果');
 const rows=db.prepare('select text from messages where session_id=? order by id').all(a.session.id);
 assert.equal(rows.length,2);assert.equal(rows[1].text,'重试后的最新结果');
 await assert.rejects(r.updateHomeworkReply(b.session.id,1,'串会话'));assert.equal(db.prepare('select count(*) n from messages where session_id=?').get(b.session.id).n,0);db.close();
});

test('imported status cannot be changed locally; sync updates the same identity',async()=>{
 const {db,r}=await harness();await r.saveHomeworkCourse('7','2026 / 1','课程A','10:20','schedule-1','a',[task()]);
 const created=db.prepare('select created_at from tasks').get().created_at;
 let [t]=await r.listTasks();await assert.rejects(r.updateTask({...t,status:'completed',done:true}),/read-only/);
 await r.saveHomeworkCourse('7','2026 / 1','课程A','10:20','schedule-1','b',[task()]);
 [t]=await r.listTasks();assert.equal(t.status,'pending');assert.equal(t.done,false);assert.equal((await r.listTasks()).length,1);assert.equal(db.prepare('select created_at from tasks').get().created_at,created);
 await r.saveHomeworkCourse('7','2026 / 1','课程A','10:20','schedule-1','c',[task('2','课程A','awaiting_review')]);
 await assert.rejects(r.updateTask({...task('2'),status:'completed'}),/read-only/);db.close();
});

test('deadline warning uses China time, 12-hour boundary and pending status only',()=>{
 const now=Date.parse('2026-11-04T08:00:00+08:00');
 const t={...task(),lastSyncedAt:now,deadline:'11-04 20:00'};
 assert.equal(api.homeworkUrgent(t,now),true);
 assert.equal(api.homeworkUrgent({...t,deadline:'11-04 20:01'},now),false);
 assert.equal(api.homeworkUrgent({...t,status:'awaiting_review'},now),false);
 assert.equal(api.homeworkUrgent({...t,status:'completed',done:true},now),false);
 assert.equal(api.homeworkUrgent({...t,deadline:'未设置截止时间'},now),false);
 assert.equal(api.homeworkUrgent({...t,deadline:'2026-02-30 12:00'},now),false);
 assert.equal(api.homeworkDeadline({...t,deadline:'01-01 00:30',lastSyncedAt:Date.parse('2026-12-31T23:00:00+08:00')},now),Date.parse('2027-01-01T00:30:00+08:00'));
 assert.equal(api.homeworkDeadline({...t,deadline:'11月04日 · 周三 20:00'},now),Date.parse('2026-11-04T20:00:00+08:00'));
});

test('sort strictly prioritizes state, manual source, deadline and then course',()=>{
 const now=Date.parse('2026-11-04T08:00:00+08:00');
 const a=(id,status,source,deadline,course)=>({...task(),id,status,source,deadline,course,lastSyncedAt:now});
 const items=[a('done','completed','','11-01 00:00','A'),a('review','awaiting_review','','11-01 00:00','A'),
 a('remote','pending','remote','11-01 00:00','A'),a('manual-late','pending','','11-05 00:00','A'),
 a('early-B','pending','','11-04 00:00','B'),a('same-A','pending','','11-04 00:00','A')];
 assert.deepEqual(api.sortedHomework(items,now).map(t=>t.id),['same-A','early-B','manual-late','remote','review','done']);
 assert.equal(items[0].id,'done');
});

function modelCall(name,args,id='call'){return {status:'tools',toolCalls:[{id,type:'function',function:{name,arguments:JSON.stringify(args)}}]};}
test('actual agent selects one requested course, observes timeout, retries and queries after saving',async()=>{
 const steps=[modelCall('read_current_courses',{}),modelCall('select_courses',{courses:['A']}),modelCall('sync_course',{course:'A'}),modelCall('sync_course',{course:'A'}),modelCall('query_homework',{course:'A',status:'pending'}),{status:'success',text:'已同步A'}];
 const seen=[];let reads=0;
 const result=JSON.parse(await runHomeworkAgent(JSON.stringify({runId:'agent',userText:'只更新A，再查未交作业'}),{
 isCancelled:()=>false,async complete(messages){const history=JSON.parse(messages);if(reads===1&&steps.length===3)assert.ok(history.some(m=>m.role==='tool'&&m.content.includes('timeout')));return JSON.stringify(steps.shift());},
 async execute(name,args){seen.push(name);if(name==='read_current_courses')return JSON.stringify({status:'ok',courses:['A','B']});if(name==='sync_course')return JSON.stringify(++reads===1?{status:'error',errorCode:'timeout',message:'加载超时'}:{status:'ok',message:'已保存1项'});return JSON.stringify({status:'ok',tasks:[]});}
 }));
 assert.equal(result.results.length,1);assert.equal(result.results[0].course,'A');assert.equal(result.results[0].status,'ok');assert.equal(result.finished,true);assert.equal(result.modelCalls,6);assert.equal(result.toolCalls,5);assert.deepEqual(seen,['read_current_courses','sync_course','sync_course','query_homework']);
});

test('agent refuses outside-course writes and non-retryable retries, and cannot finish before selected courses are handled',async()=>{
 const steps=[modelCall('read_current_courses',{}),modelCall('select_courses',{courses:['A','B']}),modelCall('sync_course',{course:'history'}),modelCall('sync_course',{course:'A'}),modelCall('sync_course',{course:'A'}),{status:'success',text:'都完成了'},modelCall('sync_course',{course:'B'}),{status:'success',text:'A未匹配，B完成'}];
 const saved=[];const result=JSON.parse(await runHomeworkAgent('{"runId":"r","userText":"同步全部作业"}',{isCancelled:()=>false,async complete(){return JSON.stringify(steps.shift());},async execute(name,args){if(name==='read_current_courses')return '{"status":"ok","courses":["A","B"]}';const {course}=JSON.parse(args);saved.push(course);return JSON.stringify(course==='A'?{status:'error',message:'未匹配'}:{status:'ok',message:'已保存'});}}));
 assert.deepEqual(saved,['A','B']);assert.equal(result.results.length,2);assert.equal(result.finished,true);assert.deepEqual(result.pendingCourses,[]);
});

test('agent stops on expired login, retaining successful results and reporting pending courses',async()=>{
 const steps=[modelCall('read_current_courses',{}),modelCall('select_courses',{courses:['A','B','C']}),modelCall('sync_course',{course:'A'}),modelCall('sync_course',{course:'B'})];
 const result=JSON.parse(await runHomeworkAgent('{"runId":"r"}',{isCancelled:()=>false,async complete(){return JSON.stringify(steps.shift());},async execute(name,args){if(name==='read_current_courses')return '{"status":"ok","courses":["A","B","C"]}';return JSON.stringify(JSON.parse(args).course==='A'?{status:'ok',message:'已保存'}:{status:'error',errorCode:'login',message:'重新登录'});}}));
 assert.equal(result.results[0].status,'ok');assert.equal(result.results[1].status,'error');assert.deepEqual(result.pendingCourses,['C']);assert.match(result.error,/登录/);assert.equal(result.finished,false);
});

test('persistent agent checkpoint restores only successful courses and resumes pending work after restart',async()=>{
 const checkpoints=[];let steps=[modelCall('read_current_courses',{}),modelCall('select_courses',{courses:['A','B']}),modelCall('sync_course',{course:'A'}),{status:'error'}];
 const ports={isCancelled:()=>false,async complete(){return JSON.stringify(steps.shift());},async execute(name,args){
   if(name==='agent_checkpoint'){checkpoints.push(JSON.parse(args));return '{"status":"ok"}';}
   if(name==='read_current_courses')return '{"status":"ok","courses":["A","B"]}';return '{"status":"ok","message":"saved"}';
 }};
 const first=JSON.parse(await runHomeworkAgent(JSON.stringify({runId:'r1',goalId:'goal',userText:'同步全部',persist:true}),ports));
 assert.equal(first.results[0].course,'A');assert.deepEqual(first.pendingCourses,['B']);assert.equal(checkpoints.at(-1).finished,false);
 const checkpoint=JSON.stringify(checkpoints.at(-1));const synced=[];
 steps=[modelCall('read_current_courses',{}),modelCall('sync_course',{course:'B'}),{status:'success',text:'已处理全部'}];
 const oldExecute=ports.execute;ports.execute=async(name,args)=>{if(name==='sync_course')synced.push(JSON.parse(args).course);return oldExecute(name,args)};
 const second=JSON.parse(await runHomeworkAgent(JSON.stringify({runId:'r2',goalId:'new-goal',userText:'继续上次',persist:true,checkpoint}),ports));
 assert.deepEqual(synced,['B']);assert.equal(second.results.length,2);assert.equal(checkpoints.at(-1).finished,true);assert.equal(checkpoints.at(-1).userText,'同步全部');
});

test('checkpoint storage is separated by account and timetable and survives repository recreation',async()=>{
 const {db,r}=await harness();const raw=JSON.stringify({goalId:'g',userText:'sync',selected:['A'],results:[],finished:false});
 await r.saveHomeworkAgentState('7','schedule-1',raw);
 const reopened=new api.StudyRepository(port(db));await reopened.initialize([]);
 assert.equal(await reopened.readHomeworkAgentState('7','schedule-1'),raw);
 assert.equal(await reopened.readHomeworkAgentState('8','schedule-1'),'');assert.equal(await reopened.readHomeworkAgentState('7','other'),'');
 await assert.rejects(reopened.saveHomeworkAgentState('7','other',raw));db.close();
});

test('native service executes the real model graph and sends only business metadata to model tools',async()=>{
 const {db,r}=await harness();
 const steps=[modelCall('read_current_courses',{}),modelCall('select_courses',{courses:['课程A']}),modelCall('sync_course',{course:'课程A'}),modelCall('query_homework',{course:'课程A',status:'pending'}),{status:'success',text:'已同步课程A'}];
 const page=(kind,extra={})=>({kind,account:'',next:'',title:'',term:'',items:[],total:-1,score:'',published:'',deadline:'',...extra});
 const site={progress(){},async choose(title,items){return items[0]},async read(url,kind){
  if(kind==='space')return page(kind,{next:'https://mooc1.chaoxing.com/courses'});
  if(kind==='courses')return page(kind,{account:'7',items:[{title:'课程A',key:'10:20',url:'https://mooc1.chaoxing.com/course-a'}]});
  if(kind==='course')return page(kind,{next:'https://mooc1.chaoxing.com/list'});
  if(kind==='works')return page(kind,{term:'(2026-2027-1)',total:1,items:[{title:'HW1',key:'1',status:'未交',url:'https://mooc1.chaoxing.com/detail'}]});
  return page(kind,{published:'10-09 17:00',deadline:'10-17 22:30'});
 }};
 const model={cancel(){},async complete(messages){assert.ok(!messages.includes('https://mooc1'));assert.ok(!messages.includes('cx:7:10:20'));return JSON.stringify(steps.shift());}};
 const service=new api.ChaoxingHomeworkService(r,site,model);const result=await service.run('只同步课程A，再查未交作业','goal');
 assert.equal(result.modelCalls,5);assert.equal(result.results[0].status,'ok');assert.equal((await r.listTasks())[0].published,'10-09 17:00');
 const checkpoint=JSON.parse(await r.readHomeworkAgentState('7','schedule-1'));assert.equal(checkpoint.finished,true);db.close();
});

test('manual completion persists review, grading promotes to completed, and edits cannot clear score or undo confirmation',async()=>{
 const {db,r}=await harness();await r.addTask({id:'manual',title:'作业',course:'课程A',deadline:'明天',status:'pending',done:false});
 await r.confirmManualTaskDone('manual');let [t]=await r.listTasks();assert.equal(t.status,'awaiting_review');assert.equal(t.score,undefined);
 await assert.rejects(r.updateTask({...t,status:'pending'}));
 const reopened=new api.StudyRepository(port(db));await reopened.initialize([]);assert.equal((await reopened.listTasks())[0].status,'awaiting_review');
 await reopened.gradeManualTask('manual',0);[t]=await reopened.listTasks();assert.equal(t.status,'completed');assert.equal(t.score,0);assert.equal(t.done,true);
 await assert.rejects(reopened.updateTask({...t,score:undefined}));await assert.rejects(reopened.updateTask({...t,status:'pending'}));
 await reopened.updateTask({...t,score:95});assert.equal((await reopened.listTasks())[0].score,95);
 await assert.rejects(reopened.gradeManualTask('manual',Number.NaN));
 await reopened.saveHomeworkCourse('7','2026 / 1','课程A','10:20','schedule-1','grade-protect',[task()]);
 await assert.rejects(reopened.gradeManualTask(task().id,10));db.close();
});

test('old manual completed items without scores move to review while imported local confirmations stay complete',async()=>{
 const {db,r}=await harness();await r.addTask({id:'manual',title:'旧作业',course:'课程A',deadline:'明天',done:false});
 db.exec("UPDATE tasks SET status='completed',done=1 WHERE id='manual'");
 await r.saveHomeworkCourse('7','2026 / 1','课程A','10:20','schedule-1','initial',[task()]);
 db.prepare("UPDATE tasks SET status='completed',done=1 WHERE id=?").run(task().id);
 await r.initialize([]);const tasks=await r.listTasks();assert.equal(tasks.find(t=>t.id==='manual').status,'awaiting_review');
 assert.equal(tasks.find(t=>t.source).status,'completed');db.close();
});

test('semester end is the Sunday of the last actual course week, independent of the selected date',()=>{
 const entry={id:'x',title:'A',teacher:'',location:'',weekday:3,startSection:1,endSection:2,weeks:[1,3,18],weeksText:'',startTime:'',endTime:''};
 assert.equal(api.courseScheduleEndDate('2026-09-14',[entry]),'2027-01-17');
 assert.equal(api.courseScheduleEndDate('2026-09-16',[{...entry,weekday:1,weeks:[1,3]}]),'2026-10-04');
 assert.equal(api.courseScheduleEndDate('2026-09-16',[{...entry,weekday:1,weeks:[1]}]),'');
 assert.equal(api.courseScheduleEndDate('2026-09-14',[]),'');assert.equal(api.courseScheduleEndDate('',[entry]),'');
 assert.equal(api.courseScheduleEndDate('2026-09-14',[{...entry,weeks:[1,3]},{...entry,weekday:7,weeks:[20]}]),'2027-01-31');
});

test('clear all tasks removes every status and resume state, preserves timetable/history/bindings, and rolls back on failure',async()=>{
 const {db,r}=await harness();const session=await r.createSession('demo','',[]);
 await r.addTask({id:'manual',title:'手工',course:'A',deadline:'',done:false});
 await r.saveHomeworkCourse('7','2026 / 1','课程A','10:20','schedule-1','clear-batch',[task('1'),task('2','课程A','awaiting_review'),task('3','课程A','completed')]);
 await r.saveHomeworkAgentState('7','schedule-1','{"selected":[]}');
 const faultPort=port(db),realExecute=faultPort.execute;faultPort.execute=async(sql,args)=>{if(sql.startsWith('DELETE FROM app_state'))throw Error('injected');return realExecute(sql,args)};
 const failing=new api.StudyRepository(faultPort);await assert.rejects(failing.deleteAllTasks());assert.equal((await r.listTasks()).length,4);
 await r.deleteAllTasks();assert.equal((await r.listTasks()).length,0);assert.equal(await r.readHomeworkAgentState('7','schedule-1'),'');
 assert.equal((await r.readSchedule()).importId,'schedule-1');assert.equal((await r.listSessions())[0].id,session.session.id);
 assert.equal(await r.readHomeworkBinding('7','2026 / 1','课程A'),'10:20');
 await r.saveHomeworkCourse('7','2026 / 1','课程A','10:20','schedule-1','new-sync',[task()]);assert.equal((await r.listTasks()).length,1);db.close();
});

test('sync permission is checked before site access and again before saving after account verification', async () => {
 const {db,r}=await harness();
 let allowed=false,reads=0,saves=0;
 const site={async read(_url,kind){
   reads++;
   if(kind==='space')return {next:'https://mooc1.chaoxing.com/visit/interaction'};
   allowed=false;
   return {account:'7'};
 },progress(){}};
 const service=new api.ChaoxingHomeworkService(r,site,undefined,()=>allowed);
 try {
   await assert.rejects(service.run(),/权限/);
   assert.equal(reads,0);
   allowed=true;
   service.account='7';service.runId='permission-test';service.schedule=await r.readSchedule();
   service.batches.set('课程A',{course:'课程A',key:'10:20',tasks:[task()]});
   const original=r.saveHomeworkCourse.bind(r);
   r.saveHomeworkCourse=async (...args)=>{saves++;return original(...args)};
   const result=JSON.parse(await service.execute('save_course',JSON.stringify({course:'课程A'}),'permission-test'));
   assert.notEqual(result.status,'ok');
   assert.equal(saves,0);
   assert.equal((await r.listTasks()).length,0);
 } finally {db.close();}
});
