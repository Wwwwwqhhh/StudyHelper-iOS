import assert from 'node:assert/strict';
import test from 'node:test';
import { DatabaseSync } from 'node:sqlite';
import { api } from './course-agent-test-api.mjs';

function harness(){
  const db=new DatabaseSync(':memory:');
  const port={fail:false,async execute(sql,args){if(this.fail&&sql.startsWith('INSERT INTO course_period_times'))throw Error('injected');db.prepare(sql).run(...args)},
    async query(sql,args){return db.prepare(sql).all(...args)},async begin(){db.exec('BEGIN')},async commit(){db.exec('COMMIT')},async rollback(){db.exec('ROLLBACK')}};
  return{db,port,repo:new api.StudyRepository(port)};
}
test('first launch seeds the reference times and extends within the same 24-hour day',async()=>{
  const h=harness();await h.repo.initialize([]);const value=await h.repo.readCourseTimetable();
  assert.deepEqual(value.periods.slice(0,8).map(p=>[p.startTime,p.endTime]),[
    ['08:05','08:50'],['08:55','09:40'],['10:00','10:45'],['10:50','11:35'],
    ['11:40','12:25'],['13:30','14:15'],['14:20','15:05'],['15:15','16:00']]);
  assert.deepEqual(value.periods.at(-1),{section:17,startTime:'22:45',endTime:'23:30'});
  api.validateCourseTimetable(value);assert.equal(h.db.prepare('PRAGMA user_version').get().user_version,8);h.db.close();
});
test('v3 migration retains courses, tasks and conversations and installs defaults atomically',async()=>{
  const h=harness();await h.repo.initialize([{id:'task',title:'保留',course:'',deadline:'',done:false}]);
  const session=await h.repo.createSession('demo','',[]);
  h.db.exec("INSERT INTO current_schedule VALUES (1,'old','ai_generic','https://school.test','原学期','2026-09-07',1)");
  h.db.exec('DROP TRIGGER homework_score_insert;DROP TRIGGER homework_score_update;ALTER TABLE tasks DROP COLUMN status;ALTER TABLE tasks DROP COLUMN published;ALTER TABLE tasks DROP COLUMN score;ALTER TABLE tasks DROP COLUMN source;ALTER TABLE tasks DROP COLUMN last_synced_at;DROP TABLE course_timetable;DROP TABLE course_period_times;PRAGMA user_version=3');
  await h.repo.initialize([]);
  assert.equal((await h.repo.readSchedule()).importId,'old');assert.equal((await h.repo.listTasks()).length,1);
  assert.equal((await h.repo.listSessions())[0].id,session.session.id);assert.equal((await h.repo.readCourseTimetable()).periods[5].startTime,'13:30');h.db.close();
});
test('failed v3 default seeding rolls back the schema and original data, then permits a clean retry',async()=>{
  const h=harness();await h.repo.initialize([{id:'keep',title:'原有作业',course:'',deadline:'',done:false}]);
  h.db.exec('DROP TRIGGER homework_score_insert;DROP TRIGGER homework_score_update;ALTER TABLE tasks DROP COLUMN status;ALTER TABLE tasks DROP COLUMN published;ALTER TABLE tasks DROP COLUMN score;ALTER TABLE tasks DROP COLUMN source;ALTER TABLE tasks DROP COLUMN last_synced_at;DROP TABLE course_timetable;DROP TABLE course_period_times;PRAGMA user_version=3');
  h.port.fail=true;await assert.rejects(h.repo.initialize([]));
  assert.equal(h.db.prepare('PRAGMA user_version').get().user_version,3);
  assert.equal(h.db.prepare("SELECT COUNT(*) AS count FROM sqlite_master WHERE name='course_timetable'").get().count,0);
  assert.equal((await h.repo.listTasks())[0].title,'原有作业');
  h.port.fail=false;await h.repo.initialize([]);assert.equal((await h.repo.readCourseTimetable()).periods[0].startTime,'08:05');h.db.close();
});
test('custom times survive initialize and rollback on a partial write; import clear is independent',async()=>{
  const h=harness();await h.repo.initialize([]);const value=await h.repo.readCourseTimetable();
  value.name='个人作息';value.periods[0]={section:1,startTime:'08:00',endTime:'08:45'};
  await h.repo.saveCourseTimetable(value);await h.repo.initialize([]);assert.deepEqual(await h.repo.readCourseTimetable(),value);
  h.port.fail=true;const changed=structuredClone(value);changed.name='不能留下';await assert.rejects(h.repo.saveCourseTimetable(changed));
  assert.deepEqual(await h.repo.readCourseTimetable(),value);h.port.fail=false;await h.repo.clearSchedule();assert.deepEqual(await h.repo.readCourseTimetable(),value);h.db.close();
});
for(const [name,change] of [
  ['24:00',v=>v.periods[0].startTime='24:00'],['minute overflow',v=>v.periods[0].startTime='08:60'],
  ['non-clock input',v=>v.periods[0].startTime='8:05'],['reverse time',v=>v.periods[0].endTime='08:00'],
  ['overlap',v=>v.periods[1]={section:2,startTime:'08:30',endTime:'09:15'}],
  ['fixed duration mismatch',v=>v.periods[0].endTime='08:49'],['zero duration',v=>v.duration=0],
  ['missing section',v=>v.periods[1].section=3],['empty table',v=>v.periods=[]]
])test('invalid timetable is rejected without replacing saved data: '+name,async()=>{
  const h=harness();await h.repo.initialize([]);const old=await h.repo.readCourseTimetable(),value=structuredClone(old);change(value);
  await assert.rejects(h.repo.saveCourseTimetable(value));assert.deepEqual(await h.repo.readCourseTimetable(),old);h.db.close();
});
test('flexible duration allows valid midnight boundary times',()=>{
  api.validateCourseTimetable({name:'全天',fixedDuration:false,duration:45,periods:[{section:1,startTime:'00:00',endTime:'23:59'}]});
});
test('local period edits determine displayed times without changing original import or week rules',()=>{
  const entries=[{id:'network',title:'计算机网络',teacher:'黄彬彬',location:'下沙 第3教研楼415',weekday:3,startSection:6,endSection:7,
    weeks:api.parseCourseWeeks('1-5周,7-10周'),weeksText:'1-5周,7-10周',startTime:'09:00',endTime:'09:45'}];
  const timetable=api.createDefaultCourseTimetable();
  let view=api.courseViewForDate(entries,'2026-09-07','2026-09-09',timetable)[0];assert.equal(view.start,'13:30');assert.equal(view.end,'15:05');assert.equal(view.sectionsText,'第6—7节');
  timetable.periods[5]={section:6,startTime:'13:25',endTime:'14:10'};
  view=api.courseViewForDate(entries,'2026-09-07','2026-09-09',timetable)[0];assert.equal(view.start,'13:25');
  assert.equal(entries[0].startTime,'09:00');assert.equal(api.courseViewForDate(entries,'2026-09-07','2026-10-14',timetable).length,0);
});
