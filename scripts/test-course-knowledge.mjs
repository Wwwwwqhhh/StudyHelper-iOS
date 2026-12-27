import assert from 'node:assert/strict';
import test from 'node:test';
import { DatabaseSync } from 'node:sqlite';
import { readFile } from 'node:fs/promises';
import { stripTypeScriptTypes } from 'node:module';

const parts = [];
for (const path of ['models/KnowledgeModels.ets', 'services/StudyDatabaseAccess.ets', 'services/KnowledgeSearch.ets', 'services/KnowledgeStore.ets']) {
  let source = '';
  try { source = await readFile(new URL('../entry/src/main/ets/' + path, import.meta.url), 'utf8'); } catch {}
  assert.ok(source, 'Knowledge implementation must exist: ' + path);
  parts.push(source.replace(/^import\s+.*from\s+['"].*['"];?\r?\n/gm, ''));
}
const { KnowledgeStore, splitKnowledgeDocument, NETWORK_EXAMPLE_TITLE } = await import('data:text/javascript;base64,' +
  Buffer.from(stripTypeScriptTypes(parts.join('\n'), { mode: 'transform' })).toString('base64'));
function input(overrides = {}) {
  return { courseId: 'db-1', courseName: '数据库', title: '课堂笔记', format: 'md', source: 'personal',
    text: '# 事务\n\n数据库事务的原子性要求所有操作全部完成，或者全部撤销。\n\n## 隔离性\n\n并发事务通过隔离避免脏读。', ...overrides };
}
async function harness() {
  const db = new DatabaseSync(':memory:');
  db.exec("PRAGMA user_version=8; CREATE TABLE sentinel(value TEXT); INSERT INTO sentinel VALUES('existing');");
  const port = {
    fail: undefined,
    async execute(sql,args) { if(this.fail?.(sql)) throw new Error('Injected failure'); db.prepare(sql).run(...args); },
    async query(sql,args) { return db.prepare(sql).all(...args); },
    async begin(){ db.exec('BEGIN'); }, async commit(){db.exec('COMMIT');}, async rollback(){db.exec('ROLLBACK');}
  };
  const store = new KnowledgeStore(port); await store.initialize();
  return {db,port,store};
}
test('SQLite persistence, course identity, counts and existing data survive initialize/reopen', async () => {
  const {db,port,store} = await harness();
  const a = await store.importDocument(input());
  await store.importDocument(input({courseId:'db-2',courseName:'数据库实验'}));
  const reopened = new KnowledgeStore(port); await reopened.initialize();
  assert.deepEqual(await reopened.getDocument(a.id), a);
  assert.equal((await reopened.listCourses()).length,2);
  assert.equal((await reopened.listCourses())[0].documentCount,1);
  assert.equal((await reopened.listCourses())[0].enabledCount,1);
  assert.equal((await reopened.listDocuments('db-1')).length,1);
  assert.equal(db.prepare('PRAGMA user_version').get().user_version,8);
  assert.equal(db.prepare('SELECT value FROM sentinel').get().value,'existing');
  db.close();
});
test('duplicate content in a course rejected, same content in another course allowed',async()=>{
  const {db,store}=await harness(); await store.importDocument(input());
  await assert.rejects(store.importDocument(input({title:'renamed'})),/已存在/);
  await store.importDocument(input({courseId:'different'}));
  assert.equal((await store.listDocuments()).length,2); db.close();
});
test('schedule import preserves existing courses and documents, adds empty folders once, and sorts by enabled count', async () => {
  const {db,port,store} = await harness();
  try {
    const old = await store.importDocument(input({courseId:'schedule-old',courseName:'数据库 · 王老师'}));
    const otherTeacher = await store.importDocument(input({courseId:'schedule-other',courseName:'数据库 · 张老师',
      text:'另一位老师的数据库资料，聚焦查询计划。'}));
    await store.setEnabled(otherTeacher.id,false);
    await store.initialize();
    const entries = [
      {id:'new-id',title:'数据库',teacher:'王老师'},
      {id:'other-meeting',title:'数据库',teacher:'王老师'},
      {id:'other-teacher',title:'数据库',teacher:'张老师'},
      {id:'another-course',title:'人工智能',teacher:'李老师'}
    ];
    assert.equal(await store.syncScheduleCourses(entries, true),1);
    const populated = await store.listCourses();
    assert.deepEqual(populated.map(course=>[course.name,course.enabledCount]),[['数据库',1],['人工智能',0]]);
    assert.equal(populated[0].id,old.courseId);
    const folder = populated[1];
    assert.deepEqual(await store.listDocuments(folder.id),[]);
    await store.setEnabled(old.id,false);
    await store.importDocument(input({courseId:folder.id,courseName:folder.name}));
    const reopened = new KnowledgeStore(port); await reopened.initialize();
    assert.equal(await reopened.syncScheduleCourses(entries.map(entry=>({...entry,id:entry.id+'-changed'})),true),0);
    assert.deepEqual((await reopened.listCourses()).map(course=>course.id),[folder.id,old.courseId]);
    assert.equal((await reopened.getDocument(old.id)).revisionId,old.revisionId);
    assert.equal((await reopened.getDocument(otherTeacher.id)).courseId,old.courseId);
  } finally { db.close(); }
});

test('folder deletion removes all versions and files atomically without affecting another course', async () => {
  const {db,port,store}=await harness();
  try {
    await store.syncScheduleCourses([{title:'数据库'},{title:'操作系统'}],true);
    const folders=await store.listCourses();
    const folder=folders.find(course=>course.name==='数据库');
    const other=folders.find(course=>course.name==='操作系统');
    const first=await store.importDocument(input({courseId:folder.id,filePath:'/private/first.md'}));
    await store.importDocument(input({courseId:folder.id,replaceId:first.id,text:'不同版本的笔记',filePath:'/private/new.md'}));
    await store.importDocument(input({courseId:other.id,courseName:other.name}));
    port.fail=sql=>sql.startsWith('DELETE FROM knowledge_folders');
    await assert.rejects(store.removeCourse(folder.id),/Injected/);
    assert.ok(await store.getDocument(first.id,first.revisionId));
    port.fail=undefined;
    assert.deepEqual(await store.removeCourse(folder.id),['/private/first.md','/private/new.md']);
    assert.deepEqual((await store.listCourses()).map(course=>course.id),[other.id]);
    assert.equal(await store.getDocument(first.id,first.revisionId),undefined);
  } finally {db.close();}
});

test('unreadable visual originals are retained without searchable chunks and searchable slide numbers are preserved', async () => {
  const {db,store}=await harness();
  try {
    const photo=await store.importDocument(input({format:'png',text:'',pages:[{page:1,text:''}],filePath:'/private/photo.png'}));
    assert.equal(photo.enabled,false);
    await store.setEnabled(photo.id,true);
    assert.equal((await store.getDocument(photo.id)).enabled,false);
    const slides=await store.importDocument(input({format:'pptx',text:'幻灯片讲解 TCP 流量控制。',
      pages:[{page:1,text:''},{page:2,text:'幻灯片讲解 TCP 流量控制。'}],filePath:'/private/slides.pptx'}));
    const [hit]=await store.search('TCP 流量控制');
    assert.equal(hit.documentId,slides.id);
    assert.equal(hit.page,2);
  } finally {db.close();}
});

test('built-in sample moves into the timetable course with original citation IDs and stays deleted after reopening', async () => {
  const {db,port,store} = await harness();
  try {
    const sample = await store.importDocument(input({courseId:'builtin-network-example',courseName:'示例·计算机网络',
      title:NETWORK_EXAMPLE_TITLE,source:'builtin',text:'# TCP\n\nTCP 提供可靠的字节流。'}));
    await store.setEnabled(sample.id,false);
    const entries = [{id:'entry',title:'计算机网络',teacher:'刘老师'},{id:'lab',title:'计算机网络实验',teacher:'刘老师'}];
    assert.equal(await store.syncScheduleCourses(entries,false),1);
    const [folder] = await store.listCourses();
    assert.equal(folder.name,'计算机网络');
    const moved = await store.getDocument(sample.id,sample.revisionId);
    assert.equal(moved.courseId,folder.id);
    assert.equal(moved.enabled,false);
    assert.equal(await store.hasNetworkExampleOrRemoval(),true);
    await store.setEnabled(sample.id,true);
    assert.equal((await store.search('TCP',folder.id))[0].documentId,sample.id);
    await store.removeDocument(sample.id);
    const reopened = new KnowledgeStore(port); await reopened.initialize();
    assert.equal(await reopened.hasNetworkExampleOrRemoval(),true);
    assert.equal(await reopened.syncScheduleCourses(entries,true),1);
    assert.deepEqual(await reopened.listDocuments(),[]);
  } finally { db.close(); }
});
test('replacement preserves document id, old revision and enabled choice; failure rolls back',async()=>{
  const {db,port,store}=await harness(); const old=await store.importDocument(input());
  await store.setEnabled(old.id,false);
  port.fail=sql=>sql.startsWith('INSERT INTO knowledge_chunks');
  await assert.rejects(store.importDocument(input({replaceId:old.id,text:'# 索引\nB树索引加速范围查找。'})),/Injected/);
  assert.equal((await store.getDocument(old.id)).revisionId,old.revisionId);
  port.fail=undefined;
  const next=await store.importDocument(input({replaceId:old.id,text:'# 索引\nB树索引加速范围查找。'}));
  assert.equal(next.id,old.id); assert.notEqual(next.revisionId,old.revisionId); assert.equal(next.enabled,false);
  assert.equal((await store.getDocument(old.id,old.revisionId)).text,old.text);
  assert.deepEqual(await store.search('原子性'),[]);
  await assert.rejects(store.importDocument(input({replaceId:old.id,courseId:'other'})),/课程/);
  db.close();
});
test('cancellation before and during publish leaves current revision untouched',async()=>{
  const {db,port,store}=await harness(); const old=await store.importDocument(input());
  await assert.rejects(store.importDocument(input({replaceId:old.id,text:'新的有效资料'}),()=>true),/取消/);
  let cancelled=false; const execute=port.execute.bind(port);
  port.execute=async(sql,args)=>{await execute(sql,args); if(sql.startsWith('INSERT INTO knowledge_chunks')) cancelled=true;};
  await assert.rejects(store.importDocument(input({replaceId:old.id,text:'新的有效资料'}),()=>cancelled),/取消/);
  assert.equal((await store.getDocument(old.id)).revisionId,old.revisionId);
  assert.equal(db.prepare('SELECT COUNT(*) n FROM knowledge_revisions').get().n,1); db.close();
});
test('Chinese alias, English abbreviation, course filtering, weak relevance and lifecycle',async()=>{
  const {db,store}=await harness();
  const a=await store.importDocument(input());
  await store.importDocument(input({courseId:'network',courseName:'计算机网络',text:'# 传输控制协议\nTCP（Transmission Control Protocol）提供可靠的字节流传输。'}));
  assert.equal((await store.search('事务原子性','db-1'))[0].documentId,a.id);
  assert.equal((await store.search('不可分割性','db-1'))[0].documentId,a.id);
  assert.equal((await store.search('tcp'))[0].courseId,'network');
  assert.deepEqual(await store.search('TCP','db-1'),[]);
  assert.deepEqual(await store.search('为什么太阳有黑子'),[]);
  assert.deepEqual(await store.search('请解释一下什么是知识'),[]);
  await store.setEnabled(a.id,false); assert.deepEqual(await store.search('原子性','db-1'),[]);
  await store.setEnabled(a.id,true); assert.ok((await store.search('原子性','db-1')).length);
  await store.removeDocument(a.id); assert.equal(await store.getDocument(a.id),undefined);
  assert.deepEqual(await store.search('原子性','db-1'),[]);
  assert.equal(db.prepare('SELECT COUNT(*) n FROM knowledge_chunks WHERE document_id=?').get(a.id).n,0);
  db.close();
});
test('structure, formulas, page locations, limits and SQL-looking text preserved',async()=>{
  const {db,store}=await harness();
  const text='# 导数\n\n定义：导数是变化率。\n\n$$f\'(x)=lim_{h→0}(f(x+h)-f(x))/h$$\n\n例题：求 x² 的导数。\n解答：2x。';
  const chunks=splitKnowledgeDocument(text,[]); assert.ok(chunks.some(c=>c.text.includes('$$')&&c.text.includes('例题')));
  const doc=await store.importDocument(input({title:"x'); DROP TABLE sentinel; --",format:'pdf',text:'导数定义\n积分定义',pages:[{page:1,text:'导数定义：函数变化率。'},{page:2,text:'积分定义：累积量。'}]}));
  const hit=(await store.search('积分',undefined,1))[0]; assert.equal(hit.page,2); assert.equal(hit.revisionId,doc.revisionId);
  assert.equal((await store.search('定义',undefined,1)).length,1);
  assert.equal(db.prepare('SELECT COUNT(*) n FROM sentinel').get().n,1);
  await assert.rejects(store.importDocument(input({text:'   '})),/正文/);
  await assert.rejects(store.importDocument(input({format:'pdf',pages:[{page:0,text:'错误页码'}]})),/页/); db.close();
});
test('synthetic retrieval timing is measured without claiming real-course recall',async()=>{
  const {db,store}=await harness(); const start=performance.now();
  for(let i=0;i<30;i++) await store.importDocument(input({text:`# 事务 ${i}\n原子性保证全部完成或者全部撤销。编号${i}`}));
  const importMs=performance.now()-start; const samples=[];
  for(let i=0;i<20;i++){const begin=performance.now(); assert.ok((await store.search('原子性')).length);samples.push(performance.now()-begin);}
  samples.sort((a,b)=>a-b); console.log(JSON.stringify({syntheticDocuments:30,importMs,p50:samples[10],p95:samples[19]}));db.close();
});
test('long untitled body recall, Chinese paraphrase, abbreviation and same-term course isolation',async()=>{
  const {db,store}=await harness();
  const a=await store.importDocument(input({title:'第九讲',text:'# 课堂记录\n'+ '本节介绍关系数据的处理。'.repeat(160)+'\n\n原子性也称不可分割性：银行转账中扣款与入账必须一起成功或一起撤销。'}));
  const b=await store.importDocument(input({courseId:'net',courseName:'网络',title:'第十讲',text:'# 课堂记录\n传输控制协议通过确认和重传实现可靠传输；Transmission Control Protocol 简称 TCP。'}));
  const c=await store.importDocument(input({courseId:'physics',courseName:'物理',title:'第九讲',text:'# 课堂记录\n原子性讨论微观物质不可无限细分的性质，与数据库事务无关。'}));
  assert.equal((await store.search('不可分割性 银行转账','db-1'))[0].documentId,a.id);
  assert.equal((await store.search('TCP 可靠传输','net'))[0].documentId,b.id);
  assert.equal((await store.search('原子性','physics'))[0].documentId,c.id);
  assert.equal((await store.search('原子性','db-1'))[0].documentId,a.id);
  assert.deepEqual(await store.search('TCP 可靠传输','physics'),[]);
  assert.deepEqual(await store.search('泊松分布的矩母函数','db-1'),[]);db.close();
});
test('worked-example conditions and answer stay together across paragraph budget and answer heading',()=>{
  const text='# 例题一\n已知：'+ '转账必须同时满足余额充足与账户有效。'.repeat(100)+'\n\n题目：如何避免部分扣款？\n\n## 解答\n使用事务的原子性，失败全部回滚。\n\n# 后续知识\n索引加速查找。';
  const chunks=splitKnowledgeDocument(text,[]);
  const condition=chunks.find(c=>c.text.includes('已知：'));
  assert.ok(condition.text.includes('失败全部回滚'), 'retrieved condition must include its worked answer');
  assert.ok(!condition.text.includes('索引加速查找'));
});
test('course and retrieval ordering does not require platform locale collation support',async()=>{
  const {db,store}=await harness();
  await store.importDocument(input());await store.importDocument(input({courseId:'other',courseName:'另一课程'}));
  const original=String.prototype.localeCompare;
  try {
    String.prototype.localeCompare=function(){throw new Error('Invalid collation');};
    assert.equal((await store.listCourses()).length,2);
    assert.equal((await store.search('原子性')).length,2);
  } finally { String.prototype.localeCompare=original; db.close(); }
});
test('PDF cross-page worked answer accompanies a matched question with exact page provenance',async()=>{
  const {db,store}=await harness();
  const pages=[{page:1,text:'例题：银行转账，已知账户 A 扣款成功而账户 B 入账失败。应如何处理？'},
    {page:2,text:'解答：使用事务原子性，撤销 A 的扣款，避免部分更新。'},
    {page:3,text:'# 其他内容\n索引可以提高查询速度。'}];
  const doc=await store.importDocument(input({format:'pdf',text:pages.map(p=>p.text).join('\n'),pages}));
  const hits=await store.search('银行转账',undefined,1);
  assert.deepEqual(hits.map(h=>h.page),[1,2]);
  assert.ok(hits[1].text.includes('撤销 A 的扣款'));
  assert.ok(hits.every(h=>h.documentId===doc.id&&h.revisionId===doc.revisionId));
  const reverse=await store.search('原子性',undefined,1);
  assert.deepEqual(reverse.map(h=>h.page),[1,2]);
  db.close();
});
test('natural questions remove question framing without diluting topical relevance',async()=>{
  const {db,store}=await harness();
  await store.importDocument(input({title:'课堂记录',text:'数据库事务的原子性要求所有操作全部完成，或者全部撤销。'}));
  for(const query of ['如何理解原子性','原子性有什么作用','请解释一下原子性是什么意思','能否说明原子性的含义','数据库事务原子性应该怎么理解']) {
    assert.ok((await store.search(query)).length,query);
  }
  for(const query of ['如何理解太阳黑子','原子性与量子纠缠之间有什么关系','银行理财有什么作用','请解释一下什么是知识']) {
    assert.deepEqual(await store.search(query),[],query);
  }
  db.close();
});
test('delete returns unique managed originals from all revisions only after successful commit',async()=>{
  const {db,port,store}=await harness();
  const old=await store.importDocument(input({filePath:'knowledge/old.pdf'}));
  await store.importDocument(input({replaceId:old.id,text:'第二版本资料正文',filePath:'knowledge/current.pdf'}));
  await store.importDocument(input({replaceId:old.id,text:'第三版本资料正文',filePath:'knowledge/current.pdf'}));
  port.fail=sql=>sql.startsWith('DELETE FROM knowledge_revisions');
  let cleanup;
  await assert.rejects(async()=>{cleanup=await store.removeDocument(old.id);},/Injected/);
  assert.equal(cleanup,undefined);
  assert.ok(await store.getDocument(old.id));
  assert.equal((await store.getDocument(old.id,old.revisionId)).filePath,'knowledge/old.pdf');
  assert.equal(db.prepare('SELECT COUNT(*) n FROM knowledge_revisions').get().n,3);
  port.fail=undefined;
  const commit=port.commit;
  port.commit=async()=>{throw new Error('Injected commit failure');};
  await assert.rejects(async()=>{cleanup=await store.removeDocument(old.id);},/commit failure/);
  assert.equal(cleanup,undefined);
  assert.ok(await store.getDocument(old.id));
  assert.equal(db.prepare('SELECT COUNT(*) n FROM knowledge_revisions').get().n,3);
  assert.ok(db.prepare('SELECT COUNT(*) n FROM knowledge_chunks').get().n>0);
  port.commit=commit;
  assert.deepEqual((await store.removeDocument(old.id)).sort(),['knowledge/current.pdf','knowledge/old.pdf']);
  assert.equal(await store.getDocument(old.id),undefined);
  assert.deepEqual(await store.removeDocument('missing'),[]);
  const empty=await store.importDocument(input());
  assert.deepEqual(await store.removeDocument(empty.id),[]); db.close();
});
test('Chinese and English conjunction variants yield equal topic scores and ranking',async()=>{
  const {db,store}=await harness();
  await store.importDocument(input({title:'课堂记录',text:'流量控制与拥塞控制关注的对象不同，分别约束接收方容量和网络容量。'}));
  await store.importDocument(input({title:'课堂记录',text:'检索流量控制和拥塞控制时，应查看另外一页。'}));
  const baseline=await store.search('流量控制与拥塞控制');
  assert.equal(baseline.length,2);
  assert.equal(baseline[0].score,baseline[1].score);
  for(const query of ['流量控制和拥塞控制','流量控制及拥塞控制','流量控制 and 拥塞控制']) {
    const hits=await store.search(query);
    assert.deepEqual(hits.map(h=>[h.id,h.score]),baseline.map(h=>[h.id,h.score]),query);
  }
  await store.importDocument(input({courseId:'english',text:'Flow control and congestion control regulate different bottlenecks.'}));
  assert.equal((await store.search('flow control and congestion control','english'))[0].score,
    (await store.search('flow control congestion control','english'))[0].score);
  assert.deepEqual(await store.search('流量控制和量子纠缠'),[]);db.close();
});
