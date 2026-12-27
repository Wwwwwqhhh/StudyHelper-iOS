import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile, mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { stripTypeScriptTypes } from 'node:module';

const paths = ['models/StudyModels.ets','models/StudyPersistenceModels.ets','models/CourseImportModels.ets',
  'models/WrongQuestionModels.ets','mock/WrongQuestionExamples.ets','services/CourseTimetableService.ets','services/CourseScheduleDate.ets',
  'services/StudyDatabaseAccess.ets','services/CourseScheduleStore.ets','services/WrongQuestionReview.ets',
  'services/WrongQuestionStore.ets','services/WrongQuestionStudyService.ets','services/WrongQuestionNotesService.ets','services/WrongQuestionAnswerDraftService.ets','services/RootBackService.ets',
  'services/StudyRepository.ets','services/WrongQuestionImageService.ets','services/AIWrongQuestionService.ets','services/ChaoxingHomeworkService.ets','services/ChaoxingWrongQuestionService.ets','services/WrongQuestionAnalysisService.ets','application/WrongQuestionNotebookController.ets'];
const source = (await Promise.all(paths.map(async p =>
  (await readFile(new URL('../entry/src/main/ets/'+p,import.meta.url),'utf8').catch(e=>{
    if(e.code==='ENOENT')return '';throw e;
  })).replace(/^import .*;\r?\n/gm,'')))).join('\n');
const api = await import('data:text/javascript;base64,'+Buffer.from(stripTypeScriptTypes(source,{mode:'transform'})).toString('base64'));
function port(db){ return { fail:undefined, async execute(s,a){if(this.fail?.(s))throw Error('write failed');db.prepare(s).run(...a)},
  async query(s,a){return db.prepare(s).all(...a)},async begin(){db.exec('BEGIN')},async commit(){db.exec('COMMIT')},async rollback(){db.exec('ROLLBACK')} }; }
async function harness(path=':memory:'){
  const db=new DatabaseSync(path);const p=port(db);const repo=new api.StudyRepository(p);await repo.initialize([]);
  assert.equal(typeof repo.wrongQuestions,'function','repository must expose the separate wrong-question store');
  return {db,p,repo,store:repo.wrongQuestions()};
}
const input=(title='题目',text='求解 x + 1 = 2',images=[])=>({title,content:{text,images},answer:'x = 1',notes:'移项要变号'});

test('last wrong answer changes only on a wrong grade, including older submissions graded later',async()=>{
 const h=await harness();try{
  const f=await h.store.createFolder('数学');const initial={text:'原错答',images:[]};
  const q=await h.store.createQuestion(f.id,{...input(),initialAnswer:initial});
  const a=await h.store.submitAnswer(q.id,{text:'未批改',images:[]});
  assert.deepEqual(await h.store.readLastWrongAnswer(q.id),initial);
  await h.store.gradeAnswer(a.id,true);assert.deepEqual(await h.store.readLastWrongAnswer(q.id),initial);
  const b=await h.store.submitAnswer(q.id,{text:'后来判错',images:[]});
  await h.store.gradeAnswer(b.id,false);assert.equal((await h.store.readLastWrongAnswer(q.id)).text,'后来判错');
  await h.store.submitAnswer(q.id,{text:'再次未批改',images:[]});
  assert.equal((await h.store.readLastWrongAnswer(q.id)).text,'后来判错');
 }finally{h.db.close()}
});

test('question and reference editing persist text and images, reject empty stem, and stay disabled in review',async()=>{
 const h=await harness();try{
  const f=await h.store.createFolder('数学');const q=await h.store.createQuestion(f.id,input());
  const c=new api.WrongQuestionNotebookController(h.store,{async pick(){return 'file:///new.png'},async remove(){},changed(){}});
  await c.openFolder(f.id);await c.openQuestion(q.id);c.editContent('question');c.changeContentText('question','新题目');
  assert.equal(await c.pickContentImage('question',false),true);assert.equal(await c.flushContent(),true);
  let saved=await h.store.readQuestion(q.id);assert.equal(saved.content.text,'新题目');assert.deepEqual(saved.content.images,['file:///new.png']);
  c.editContent('answer');c.changeContentText('answer','新答案');await c.pickContentImage('answer',false);await c.flushContent();
  saved=await h.store.readQuestion(q.id);assert.equal(saved.answer,'新答案');assert.deepEqual(saved.answerImages,['file:///new.png']);
  await c.removeContentImage('question','file:///new.png');c.changeContentText('question','');assert.equal(await c.flushContent(),false);
  assert.equal((await h.store.readQuestion(q.id)).content.text,'新题目');
  c.changeContentText('question','恢复非空');await c.flushContent();c.back();await c.startReview();
  c.changeContentText('question','回顾不能改');assert.equal(await c.pickContentImage('answer',false),false);
  assert.equal((await h.store.readQuestion(q.id)).content.text,'恢复非空');await c.close();
 }finally{h.db.close()}
});

test('removing or replacing an image after its first autosave failure cleans the unsaved old file',async()=>{
 for(const replacement of [false,true]){
  const h=await harness();try{
   const f=await h.store.createFolder('数学');const q=await h.store.createQuestion(f.id,input());const removed=[];let n=0;
   const c=new api.WrongQuestionNotebookController(h.store,{async pick(){return 'file:///private/wrong-question-images/edit-'+(++n)+'.png'},async remove(p){removed.push(p)},changed(){}});
   await c.openFolder(f.id);await c.openQuestion(q.id);c.editContent('question');
   h.p.fail=s=>s.startsWith('UPDATE wrong_questions SET content=');assert.equal(await c.pickContentImage('question',false),false);
   const old=c.snapshot().questionEdit.images[0];h.p.fail=undefined;
   if(replacement)assert.equal(await c.pickContentImage('question',false,old),true);else assert.equal(await c.removeContentImage('question',old),true);
   assert.deepEqual(removed,[old]);assert.equal((await h.store.readQuestion(q.id)).content.images.includes(old),false);await c.close();
  }finally{h.db.close()}
 }
});

test('review grades each question once, completes on the last ungraded question even off last page',async()=>{
 const h=await harness();try{
  const f=await h.store.createFolder('数学');const a=await h.store.createQuestion(f.id,input('一'));const b=await h.store.createQuestion(f.id,input('二'));
  const c=new api.WrongQuestionNotebookController(h.store,{async pick(){return null},async remove(){},changed(){}});
  await c.openFolder(f.id);await c.startReview();const first=c.snapshot().question.id;await c.nextReview();c.changeAnswer('第二题');await c.submit();await c.grade(true);
  assert.equal(await c.submit(),false);assert.equal(c.snapshot().reviewDone,1);
  await c.previousReview();assert.equal(c.snapshot().question.id,first);c.changeAnswer('第一题');await c.submit();c.closeGrading();
  c.changeAnswer('重新提交待批改');assert.equal(await c.submit(),true);await c.grade(false);
  assert.equal(c.snapshot().route,'summary');assert.equal(c.snapshot().reviewDone,2);assert.equal(c.snapshot().reviewCorrect,1);
  assert.equal(c.snapshot().reviewReason,'completed');assert.equal(c.snapshot().reviewFinished,true);
  assert.ok(c.snapshot().reviewElapsedMs>=0);await c.close();
 }finally{h.db.close()}
});

test('partial and back exits finish a round using only graded answers, including zero graded',async()=>{
 for(const exit of ['submitted','exit']){
  const h=await harness();try{
   const f=await h.store.createFolder('数学');await h.store.createQuestion(f.id,input());await h.store.createQuestion(f.id,input('二'));
   const c=new api.WrongQuestionNotebookController(h.store,{async pick(){return null},async remove(){},changed(){}});
   await c.openFolder(f.id);await c.startReview();c.changeAnswer('未提交草稿');
   if(exit==='submitted')await c.finishReview('submitted');else {c.back();while(c.snapshot().busy)await new Promise(r=>setTimeout(r,0));}
   assert.equal(c.snapshot().route,exit==='exit'?'folder':'summary');assert.equal(c.snapshot().reviewDone,0);assert.equal(c.snapshot().reviewCorrect,0);
   assert.equal(c.snapshot().reviewReason,exit);if(exit!=='exit')c.back();assert.equal(c.snapshot().route,'folder');await c.close();
  }finally{h.db.close()}
 }
});

test('review drafts are round-only and never read, overwrite, or clear ordinary detail drafts',async()=>{
 for(const ending of ['completed','submitted','exit','close']){
  const h=await harness();try{
   const f=await h.store.createFolder('数学');const a=await h.store.createQuestion(f.id,input('一'));await h.store.createQuestion(f.id,input('二'));
   const detail={text:'详情页未提交回答',images:['file:///private/wrong-question-images/detail.png']};await h.store.saveAnswerDraft(a.id,detail);
   const removed=[];let n=0;const ports={async pick(){return 'file:///private/wrong-question-images/round-'+(++n)+'.png'},async remove(p){removed.push(p)},changed(){}};
   const c=new api.WrongQuestionNotebookController(h.store,ports);await c.openFolder(f.id);
   // Local review order is fixed for this round; test the actual first question rather than creation-time ties.
   await c.startReview();const first=c.snapshot().question.id;
   assert.equal(c.snapshot().answerText,'');assert.deepEqual(c.snapshot().answerImages,[]);
   c.changeAnswer('本轮暂存');await c.pick(false,true);const roundImage=c.snapshot().answerImages[0];await c.flushAnswer();
   await c.nextReview();await c.previousReview();assert.equal(c.snapshot().answerText,'本轮暂存');assert.deepEqual(c.snapshot().answerImages,[roundImage]);
   await c.submit();assert.deepEqual(await h.store.readAnswerDraft(a.id),detail,'review submission must not delete ordinary detail draft');
   await c.grade(true);await c.nextReview();c.changeAnswer('另一题未提交');await c.pick(false,true);const abandoned=c.snapshot().answerImages[0];
   if(ending==='completed'){await c.submit();await c.grade(false);}else if(ending==='close')await c.close();else await c.finishReview(ending);
   if(ending!=='completed')assert.ok(removed.includes(abandoned),'unsubmitted review image is removed');
   assert.deepEqual(await h.store.readAnswerDraft(a.id),detail);assert.equal(c.snapshot().answerText,'');assert.deepEqual(c.snapshot().answerImages,[]);
   if(ending==='exit')assert.equal(c.snapshot().route,'folder');
   await c.close();const reopened=new api.WrongQuestionNotebookController(h.store,ports);await reopened.openFolder(f.id);await reopened.startReview();
   assert.equal(reopened.snapshot().answerText,'');assert.deepEqual(reopened.snapshot().answerImages,[]);await reopened.finishReview('exit');
   await reopened.openQuestion(a.id);assert.equal(reopened.snapshot().answerText,detail.text);assert.deepEqual(reopened.snapshot().answerImages,detail.images);await reopened.close();
  }finally{h.db.close()}
 }
});

test('partial review statistics exclude ungraded submissions and a new round unlocks every question',async()=>{
 const h=await harness();try{
  const f=await h.store.createFolder('数学');for(let i=0;i<3;i++)await h.store.createQuestion(f.id,input('题'+i));
  const c=new api.WrongQuestionNotebookController(h.store,{async pick(){return null},async remove(){},changed(){}});
  await c.openFolder(f.id);await c.startReview();const first=c.snapshot().question.id;
  c.changeAnswer('正确');await c.submit();await c.grade(true);await c.nextReview();c.changeAnswer('待批改');await c.submit();
  await c.jumpReview(1);assert.equal(c.snapshot().graded,true);assert.equal(await c.submit(),false);
  assert.equal(await c.pick(false,true),false);await c.finishReview('submitted');
  assert.equal(c.snapshot().reviewDone,1);assert.equal(c.snapshot().reviewCorrect,1);assert.equal(c.snapshot().reviewTotal,3);
  c.back();await c.startReview();assert.equal(c.snapshot().graded,false);c.changeAnswer('本轮新答案');assert.equal(await c.submit(),true);
  await c.close();
 }finally{h.db.close()}
});

test('cancel during wrong import transaction rolls back questions and work receipt together',async()=>{
 const h=await harness();try{
  let cancelled=false;const execute=h.p.execute.bind(h.p);h.p.execute=async(s,a)=>{await execute(s,a);if(s.startsWith('INSERT OR REPLACE INTO wrong_read_works'))cancelled=true;};
  await assert.rejects(h.store.importChaoxingWork('数学','cx:7:10:20','cx:7:10:20:30',[{...input(),sourceKey:'cx:7:10:20:30:1'}],()=>cancelled),/取消/);
  assert.equal(await h.store.isWorkRead('cx:7:10:20:30'),false);assert.equal((await h.store.listFolders()).length,0);
 }finally{h.db.close()}
});

test('generated analysis preserves original notes, survives reopen and never changes grading or reference answers',async()=>{
 const h=await harness();try{
  const f=await h.store.createFolder('数学');const q=await h.store.createQuestion(f.id,input());
  const c=new api.WrongQuestionNotebookController(h.store,{async pick(){return null},async remove(){},changed(){}});
  await c.openFolder(f.id);await c.openQuestion(q.id);
  assert.equal(await c.generateAnalysis(async source=>{assert.equal(source.id,q.id);return '先两边减去1，得到 $x=1$。'}),true);
  let saved=await h.store.readQuestion(q.id);assert.match(saved.analysis,/先两边减去1/);assert.equal(saved.notes,'移项要变号');
  assert.equal(saved.answer,q.answer);assert.deepEqual(saved.review,q.review);assert.equal(saved._if_answered,false);
  assert.equal(c.snapshot().analysisOpen,true);await c.openQuestion(q.id);assert.equal(c.snapshot().notesText,saved.notes);
  assert.equal(c.toggleAnalysis(),false,'cached analysis opens without another model request');
  assert.equal(await c.generateAnalysis(async()=> {throw Error('cached analysis must not regenerate')}),true);
  c.editNotes();c.changeNotes('用户自己的备注');await c.flushNotes();
  saved=await h.store.readQuestion(q.id);assert.match(saved.analysis,/先两边/);assert.equal(saved.notes,'用户自己的备注');
  await c.close();
 }finally{h.db.close()}
});

test('leaving a question cancels late analysis persistence and missing image text is not invented for learning',async()=>{
 const h=await harness();try{
  const f=await h.store.createFolder('数学');const q=await h.store.createQuestion(f.id,input());
  const c=new api.WrongQuestionNotebookController(h.store,{async pick(){return null},async remove(){},changed(){}});
  await c.openFolder(f.id);await c.openQuestion(q.id);
  let finish;const pending=c.generateAnalysis(()=>new Promise(r=>finish=r));
  while(!finish)await new Promise(r=>setTimeout(r,0));await c.close();finish('迟到解析');
  assert.equal(await pending,false);assert.equal((await h.store.readQuestion(q.id)).notes,q.notes);
  assert.throws(()=>api.wrongQuestionFocusedPrompt({...q,content:{text:'',images:['file:///q.png']}},''),/先生成解析/);
  const prompt=api.wrongQuestionFocusedPrompt(q,'分步解法');assert.match(prompt,/分步解法/);assert.match(prompt,/A—D/);
  assert.match(prompt,/不是在重新作答/);
  const cleaned=api.wrongQuestionFocusedPrompt(q,api.mergeWrongQuestionAnalysis('来源会话：private-session','步骤一：两边减一。'));
  assert.match(cleaned,/步骤一/);assert.doesNotMatch(cleaned,/private-session|hasQuestionImages|referenceAnswer/);
 }finally{h.db.close()}
});

test('legacy combined analysis is separated once, manual notes survive, and migration rolls back on failure',async()=>{
 const h=await harness();try{
  const f=await h.store.createFolder('数学');
  const a=await h.store.createQuestion(f.id,{...input('已生成'),notes:api.mergeWrongQuestionAnalysis('用户手写 $x^2$','分步解法 $x=1$')});
  h.db.prepare('UPDATE wrong_questions SET notes=? WHERE id=?').run(api.mergeWrongQuestionAnalysis('用户手写 $x^2$','分步解法 $x=1$'),a.id);
  const automatic='学习对话 · AI判为答错\n科目：数学\n知识点：移项\n判定与讲解：两边减一。\n来源会话：old，消息：2';
  const b=await h.store.createQuestion(f.id,{...input('自动收录'),notes:automatic,sourceKey:'learning:old:question'});
  const manual=await h.store.createQuestion(f.id,{...input('手写备注'),notes:'用户的根号笔记 √2'});
  h.db.exec('ALTER TABLE wrong_questions DROP COLUMN analysis');
  h.db.prepare("DELETE FROM app_state WHERE key='wrong-notes-prose-v1'").run();
  h.p.fail=sql=>sql.startsWith('UPDATE wrong_questions SET notes_original=');
  await assert.rejects(h.repo.initialize([]),/write failed/);
  assert.equal(h.db.prepare('PRAGMA table_info(wrong_questions)').all().some(c=>c.name==='analysis'),false);
  assert.match(h.db.prepare('SELECT notes FROM wrong_questions WHERE id=?').get(a.id).notes,/原有笔记/);
  h.p.fail=undefined;await h.repo.initialize([]);
  let saved=await h.store.readQuestion(a.id);assert.match(saved.notes,/用户手写/);assert.match(saved.notes,/分步解法/);assert.match(saved.notes,/\$x\^2\$/);assert.equal(saved.analysis,'');
  assert.match(h.db.prepare('SELECT notes_original FROM wrong_questions WHERE id=?').get(a.id).notes_original,/\$x\^2\$/);
  saved=await h.store.readQuestion(b.id);assert.match(saved.notes,/两边减一/);assert.match(saved.notes,/来源会话：old/);assert.equal(saved.analysis,'');
  const prose=(await h.store.readQuestion(manual.id)).notes;assert.match(prose,/用户的根号笔记/);assert.match(prose,/√2/);
  await h.store.updateNotes(a.id,'新备注');await h.repo.initialize([]);
  assert.equal((await h.store.readQuestion(a.id)).notes,'新备注');assert.equal((await h.store.readQuestion(a.id)).analysis,'');
 }finally{h.db.close()}
});

test('first analysis expansion generates once, failures retry, and notes remain empty and independently editable',async()=>{
 const h=await harness();try{
  const f=await h.store.createFolder('数学');const q=await h.store.createQuestion(f.id,{title:'计算',content:{text:'1+1=?',images:[]}});
  const c=new api.WrongQuestionNotebookController(h.store,{async pick(){return null},async remove(){},changed(){}});
  await c.openFolder(f.id);await c.openQuestion(q.id);
  assert.equal(c.snapshot().notesText,'');assert.equal(c.toggleAnalysis(),true);
  assert.equal(await c.generateAnalysis(async()=>{throw Error('网络失败')}),false);
  assert.equal((await h.store.readQuestion(q.id)).analysis,'');assert.equal(c.toggleAnalysis(),false);assert.equal(c.toggleAnalysis(),true);
  h.p.fail=sql=>sql.startsWith('UPDATE wrong_questions SET analysis=');
  assert.equal(await c.generateAnalysis(async()=> '1与1相加得到2。'),false);
  assert.equal((await h.store.readQuestion(q.id)).notes,'');h.p.fail=undefined;
  assert.equal(await c.generateAnalysis(async()=> '1与1相加得到2。'),true);
  await c.openQuestion(q.id);assert.equal(c.toggleAnalysis(),false);
  c.editNotes();c.changeNotes('我自己的笔记 $1+1=2$');await c.flushNotes();
  const saved=await h.store.readQuestion(q.id);assert.equal(saved.analysis,'1与1相加得到2。');assert.equal(saved.notes,'我自己的笔记 $1+1=2$');
  assert.equal(h.db.prepare('SELECT notes_original FROM wrong_questions WHERE id=?').get(q.id).notes_original,'我自己的笔记 $1+1=2$');
  await h.repo.initialize([]);assert.equal((await h.store.readQuestion(q.id)).analysis,'1与1相加得到2。','next application startup must keep the cached answer');
  await c.close();
 }finally{h.db.close()}
});

test('notes keep prose and currency while removing inline and display math',()=>{
 const source=String.raw`先求速度平方 $v^2$，再代入公式：
$$E_k=\frac{1}{2}mv^2$$
注意单位。\(x+1=2\) 和 \[\sqrt{2}\] 仅是公式。
练习册价格 $100 和 $200。`;
 const result=api.wrongQuestionNotesWithoutMath(source);
 assert.match(result,/先求速度平方/);assert.match(result,/注意单位/);assert.match(result,/\$100 和 \$200/);
 assert.doesNotMatch(result,/v\^2|frac|sqrt|x\+1|E_k/);
 const plain=api.wrongQuestionNotesWithoutMath('用 x=1 核对。注意 √2 的单位，不能用 m * v 替代动能。');
 assert.match(plain,/核对/);assert.match(plain,/不能用/);assert.doesNotMatch(plain,/x=1|√2|m \* v/);
});

test('formula restoration recovers archived math without overwriting edited notes or cached analysis',async()=>{
 const h=await harness();try{
  const f=await h.store.createFolder('数学');const raw=String.raw`由 $E_k=\frac12mv^2$ 计算，注意速度平方。`;
  const a=await h.store.createQuestion(f.id,{...input('待恢复'),notes:raw});
  const b=await h.store.createQuestion(f.id,{...input('已编辑'),notes:raw});
  await h.store.saveAnalysis(a.id,String.raw`\[E_k=9\mathrm J\]`);
  h.db.prepare('UPDATE wrong_questions SET notes=? WHERE id=?').run(api.wrongQuestionNotesWithoutMath(raw),a.id);
  h.db.prepare('UPDATE wrong_questions SET notes=? WHERE id=?').run('用户后来改写的内容',b.id);
  h.db.prepare("DELETE FROM app_state WHERE key='wrong-notes-formulas-v1'").run();
  await h.repo.initialize([]);
  assert.equal((await h.store.readQuestion(a.id)).notes,raw);
  assert.equal((await h.store.readQuestion(a.id)).analysis,String.raw`\[E_k=9\mathrm J\]`);
  assert.equal((await h.store.readQuestion(b.id)).notes,'用户后来改写的内容');
  await h.repo.initialize([]);assert.equal((await h.store.readQuestion(a.id)).notes,raw);
 }finally{h.db.close()}
});

test('answer draft and imported initial answer survive reopen, only a successful submission replaces last answer',async()=>{
  const dir=await mkdtemp(join(tmpdir(),'wrong-answer-save-'));let h;
  try{
    h=await harness(join(dir,'db'));const f=await h.store.createFolder('数学');
    const initial={text:'学习通原错误回答',images:['file:///private/initial.png']};
    const q=await h.store.createQuestion(f.id,{...input(),initialAnswer:initial});
    const draft={text:'未提交的新回答',images:['file:///private/draft.png']};
    assert.deepEqual(await h.store.readLastAnswer(q.id),initial);
    await h.store.saveAnswerDraft(q.id,draft);h.db.close();h=await harness(join(dir,'db'));
    assert.deepEqual(await h.store.readAnswerDraft(q.id),draft);
    assert.deepEqual(await h.store.readLastAnswer(q.id),initial);
    assert.equal((await h.store.readQuestion(q.id)).lastAnsweredAt,null);
    h.p.fail=s=>s.startsWith('DELETE FROM wrong_answer_drafts');
    await assert.rejects(h.store.submitAnswer(q.id,draft,1000),/write failed/);h.p.fail=undefined;
    assert.deepEqual(await h.store.readLastAnswer(q.id),initial);
    assert.deepEqual(await h.store.readAnswerDraft(q.id),draft);
    assert.equal(h.db.prepare('SELECT COUNT(*) n FROM wrong_attempts').get().n,0);
    await h.store.submitAnswer(q.id,draft,1000);
    assert.deepEqual(await h.store.readAnswerDraft(q.id),{text:'',images:[]});
    assert.deepEqual(await h.store.readLastAnswer(q.id),draft);
    const latest={text:'第二次提交，同一毫秒',images:[]};await h.store.submitAnswer(q.id,latest,1000);
    assert.deepEqual(await h.store.readLastAnswer(q.id),latest);
  }finally{h?.db.close();await rm(dir,{recursive:true,force:true});}
});

test('draft replacement and deletion clean images while preserving draft and initial-answer references',async()=>{
  const h=await harness();try{
    const f=await h.store.createFolder('数学');const shared='file:///private/shared.png';
    const q=await h.store.createQuestion(f.id,{...input(),initialAnswer:{text:'初始',images:[shared]}});
    const other=await h.store.createQuestion(f.id,input('其他'));
    await h.store.saveAnswerDraft(q.id,{text:'草稿',images:[shared,'file:///private/remove.png']});
    await h.store.saveAnswerDraft(other.id,{text:'其他草稿',images:[shared]});
    await h.store.saveAnswerDraft(q.id,{text:'修改',images:[]});
    const removed=[];await h.store.cleanImages(async path=>{removed.push(path)});
    assert.deepEqual(removed,['file:///private/remove.png']);
    await h.store.deleteQuestion(f.id,q.id);await h.store.cleanImages(async path=>{removed.push(path)});
    assert.equal(removed.includes(shared),false);
    await h.store.clearFolders();await h.store.cleanImages(async path=>{removed.push(path)});
    assert.equal(removed.filter(p=>p===shared).length,1);
    assert.equal(h.db.prepare('SELECT COUNT(*) n FROM wrong_answer_drafts').get().n,0);
    assert.equal(h.db.prepare('SELECT COUNT(*) n FROM wrong_initial_answers').get().n,0);
  }finally{h.db.close();}
});

test('version 6 migration preserves questions and attempts and adds answer persistence',async()=>{
  const h=await harness();try{
    const f=await h.store.createFolder('数学');const q=await h.store.createQuestion(f.id,input());
    await h.store.submitAnswer(q.id,{text:'旧版本提交',images:[]},1234);
    h.db.exec('DROP TABLE IF EXISTS wrong_answer_drafts; DROP TABLE IF EXISTS wrong_initial_answers; PRAGMA user_version=6');
    await h.repo.initialize([]);
    assert.equal(h.db.prepare('PRAGMA user_version').get().user_version,8);
    assert.deepEqual(await h.store.readLastAnswer(q.id),{text:'旧版本提交',images:[]});
    assert.deepEqual(await h.store.readAnswerDraft(q.id),{text:'',images:[]});
    assert.equal((await h.store.readQuestion(q.id)).title,'题目');
  }finally{h.db.close();}
});

test('work read receipts are atomic and deleting a single imported question reopens only its work',async()=>{
 const h=await harness();try{
 const course='cx:7:10:20',work=course+':30';const work2=course+':31';
 assert.equal(await h.store.isWorkRead(work),false);
 const items=['101','102'].map(id=>({...input(id),sourceKey:work+':'+id,sourceWork:work,answerImages:['file:///private/wrong-question-images/reference.png'],initialAnswer:{text:'原错误答案',images:[]},titlePending:true}));
 h.p.fail=s=>s.startsWith('INSERT OR REPLACE INTO wrong_read_works');
 await assert.rejects(h.store.importChaoxingWork('数学',course,work,items),/write failed/);h.p.fail=undefined;
 assert.deepEqual(await h.store.listFolders(),[]);assert.equal(await h.store.isWorkRead(work),false);
 const saved=await h.store.importChaoxingWork('数学',course,work,items);await h.store.importChaoxingWork('数学',course,work2,[]);
 assert.equal(await h.store.isWorkRead(work),true);assert.equal(await h.store.isWorkRead(work2),true);
 const questions=await h.store.listQuestions(saved.folderId);assert.deepEqual(questions[0].answerImages,items[0].answerImages);
 assert.equal(questions[0].sourceWork,work);assert.equal(questions[0].titlePending,true);
 await h.store.updateTitle(questions[0].id,'AI标题');assert.equal((await h.store.readQuestion(questions[0].id)).titlePending,false);
 await h.store.updateNotes(questions[1].id,'本地备注保留');await h.store.deleteQuestion(saved.folderId,questions[0].id);
 assert.equal(await h.store.isWorkRead(work),false);assert.equal(await h.store.isWorkRead(work2),true);
 const repeated=await h.store.importChaoxingWork('数学',course,work,items);assert.equal(repeated.imported,1);
 assert.equal((await h.store.readQuestion(questions[1].id)).notes,'本地备注保留');
 await h.store.clearFolders();assert.equal(await h.store.isWorkRead(work),false);assert.equal(await h.store.isWorkRead(work2),false);
 }finally{h.db.close();}
});

test('course selection is remembered per account and answer images participate in shared cleanup',async()=>{
 const h=await harness();try{
 await h.store.saveSelectedCourses('7',['10:20']);await h.store.saveSelectedCourses('8',['11:21']);
 assert.deepEqual(await h.store.readSelectedCourses('7'),['10:20']);assert.deepEqual(await h.store.readSelectedCourses('8'),['11:21']);
 const f=await h.store.createFolder('数学'),shared='file:///private/wrong-question-images/reference.png';
 const a=await h.store.createQuestion(f.id,{...input('A'),answerImages:[shared]});const b=await h.store.createQuestion(f.id,{...input('B'),answerImages:[shared]});
 const removed=[];await h.store.deleteQuestion(f.id,a.id);await h.store.cleanImages(async p=>removed.push(p));assert.deepEqual(removed,[]);
 await h.store.deleteQuestion(f.id,b.id);await h.store.cleanImages(async p=>removed.push(p));assert.deepEqual(removed,[shared]);
 await h.store.clearFolders();assert.deepEqual(await h.store.readSelectedCourses('7'),[]);
 }finally{h.db.close();}
});

test('old imported questions acquire a work association when a deduplicated work is recorded',async()=>{
 const h=await harness();try{
 const course='cx:7:10:20',work=course+':30';
 const result=await h.store.importChaoxingQuestions('数学',course,[{...input(),sourceKey:work+':101'}]);
 const q=(await h.store.listQuestions(result.folderId))[0];assert.equal(q.sourceWork,'');await h.store.updateNotes(q.id,'保留旧备注');
 await h.store.importChaoxingWork('数学',course,work,[]);assert.equal((await h.store.readQuestion(q.id)).sourceWork,work);
 assert.equal((await h.store.readQuestion(q.id)).notes,'保留旧备注');await h.store.deleteQuestion(result.folderId,q.id);
 assert.equal(await h.store.isWorkRead(work),false);
 }finally{h.db.close();}
});

test('verified legacy cpi course migration preserves folder identity, edits and attempts without new duplicates',async()=>{
 const h=await harness();try{
 const old='cx:901:10:20',current='cx:7001:10:20';
 const a=await h.store.importChaoxingQuestions('数学',old,[{...input('旧题'),sourceKey:old+':30:101'}]);
 const q=(await h.store.listQuestions(a.folderId))[0];await h.store.renameFolder(a.folderId,'用户改名');await h.store.updateNotes(q.id,'保留用户笔记');
 await h.store.submitAnswer(q.id,{text:'保留回答',images:[]},1000);
 await h.store.importChaoxingWork('数学',current,current+':31',[{...input('新题'),sourceKey:current+':31:102'}]);
 await h.store.adoptLegacyChaoxingCourse(current,old);
 const folders=await h.store.listFolders();assert.equal(folders.length,1);assert.equal(folders[0].id,a.folderId);assert.equal(folders[0].name,'用户改名');
 assert.equal(folders[0].sourceKey,current);assert.equal(folders[0].count,2);
 const kept=await h.store.readQuestion(q.id);assert.equal(kept.sourceKey,current+':30:101');assert.equal(kept.sourceWork,current+':30');
 assert.equal(kept.notes,'保留用户笔记');assert.equal((await h.store.readLastAnswer(q.id)).text,'保留回答');
 assert.equal(await h.store.hasSource(current+':30:101'),true);
 await h.store.importChaoxingWork('数学',current,current+':30',[]);await h.store.deleteQuestion(a.folderId,q.id);
 assert.equal(await h.store.isWorkRead(current+':30'),false);await h.store.adoptLegacyChaoxingCourse(current,old);
 assert.equal((await h.store.listFolders()).length,1);
 }finally{h.db.close();}
});

test('real batch service plus real store adopt old cpi records before any downloads or title calls',async()=>{
 const h=await harness();try{
 h.db.prepare('INSERT INTO current_schedule VALUES(1,?,?,?,?,?,?)').run('s','test','https://example.test','2026/1','2026-09-01',1);
 h.db.prepare('INSERT INTO schedule_entries VALUES(?,?,?,?,?,?,?,?,?,?,?)').run('c','数学','','',1,1,2,'[1]','1','','');
 const root='https://mooc1.chaoxing.com',old='cx:901:10:20',current='cx:7001:10:20';
 const saved=await h.store.importChaoxingQuestions('原名称',old,[{...input(),sourceKey:old+':30:101'}]);
 const course={title:'数学',key:'10:20',status:'',url:root+'/mycourse/stu?courseid=10&clazzid=20&cpi=901'};
 const work={title:'作业',key:'30',status:'已完成',url:root+'/work/view?courseId=10&clazzId=20&workId=30&cpi=901'};
 let details=0,downloads=0,titles=0;
 const service=new api.ChaoxingWrongQuestionService(h.store,{async read(url,kind){
  if(kind==='space')return {kind,account:'7001',next:root+'/visit/interaction'};
  if(kind==='courses')return {kind,account:'7001',items:[course],total:1,next:''};
  if(kind==='course')return {kind,next:root+'/work/list'};
  return {kind:'works',items:[work],term:'数学(2026-2027-1)',total:1,next:''};
 },async readWrong(url){details++;return {url,account:'7001',course:'10',clazz:'20',work:'30',graded:true,complete:true,count:1,total:1,questions:[{key:'101',...input()}],issues:[]}},progress(){}},
 async()=>{downloads++;return 'file:///private/wrong-question-images/new.png'},async()=>{},async items=>{titles++;return items});
 assert.equal((await service.run('7001',[course])).imported,0);assert.equal(details,1);assert.equal(downloads,0);assert.equal(titles,0);
 assert.equal((await h.store.listFolders()).length,1);assert.equal((await h.store.listFolders())[0].id,saved.folderId);
 assert.equal(await h.store.hasSource(current+':30:101'),true);
 await service.run('7001',[course]);assert.equal(details,1,'completed work never opens details twice');
 }finally{h.db.close();}
});

test('controller search coalesces input without changing true counts, order or review candidates',async()=>{
 const h=await harness();try{
 const f=await h.store.createFolder('高等数学');await h.store.createFolder('物理');
 const a=await h.store.createQuestion(f.id,input('积分题','曲线面积'));await h.store.createQuestion(f.id,input('方程','求解未知数'));
 let notify=()=>{};const c=new api.WrongQuestionNotebookController(h.store,{async pick(){return null},async remove(){},changed(){notify()}});
 await c.load();c.changeFolderSearch('不匹配');c.changeFolderSearch('数学');
 await new Promise(resolve=>{notify=()=>{if(c.snapshot().filteredFolders.length===1)resolve()}});
 assert.equal(c.snapshot().folders.length,2);assert.equal(c.snapshot().filteredFolders[0].id,f.id);
 await c.openFolder(f.id);c.changeQuestionSearch('面积');
 await new Promise(resolve=>{notify=()=>{if(c.snapshot().filteredQuestions.length===1)resolve()}});
 assert.equal(c.snapshot().filteredQuestions[0].id,a.id);assert.equal(c.snapshot().questions.length,2);
 assert.equal(await c.startReview(2),true);assert.equal(c.snapshot().reviewTotal,2);await c.close();
 }finally{h.db.close();}
});

test('controller smart review validates a fixed requested plan and exposes failure without silent fallback',async()=>{
 const h=await harness();try{
 const f=await h.store.createFolder('数学');const a=await h.store.createQuestion(f.id,input('A')),b=await h.store.createQuestion(f.id,input('B'));
 let plan=[b.id,a.id];let calls=0;
 const c=new api.WrongQuestionNotebookController(h.store,{async pick(){return null},async remove(){},changed(){},async planReview(folder,count){calls++;assert.equal(folder,f.id);return plan}});
 await c.openFolder(f.id);assert.equal(await c.startSmartReview(0),false);assert.equal(calls,0);
 assert.equal(await c.startSmartReview(2),true);assert.equal(c.snapshot().question.id,b.id);assert.equal(c.snapshot().reviewTotal,2);
 await c.finishReview('exit');c.back();await c.openFolder(f.id);plan=[a.id,a.id];assert.equal(await c.startSmartReview(2),false);assert.equal(c.snapshot().route,'folder');
 assert.match(c.snapshot().error,/重复|计划/);plan=['other-folder'];assert.equal(await c.startSmartReview(1),false);
 plan=[a.id];assert.equal(await c.startSmartReview(1),true);assert.equal(c.snapshot().reviewTotal,1);await c.close();
 }finally{h.db.close();}
});

test('cancelling a smart review during the first question read cannot open a late detail page',async()=>{
 const h=await harness();try{
 const f=await h.store.createFolder('数学'),q=await h.store.createQuestion(f.id,input());
 let release,entered;const reading=new Promise(r=>{entered=r});const original=h.store.openQuestion.bind(h.store);
 h.store.openQuestion=async id=>{entered();await new Promise(r=>{release=r});return original(id)};
 const c=new api.WrongQuestionNotebookController(h.store,{async pick(){return null},async remove(){},changed(){},async planReview(){return [q.id]}});
 await c.openFolder(f.id);const pending=c.startSmartReview(1);await reading;c.cancelSmartReview();release();
 assert.equal(await pending,false);assert.equal(c.snapshot().route,'folder');await c.close();
 }finally{h.db.close();}
});

test('cancelling review during prerequisite refresh never starts a late Agent call',async()=>{
 const h=await harness();try{
 const f=await h.store.createFolder('数学'),q=await h.store.createQuestion(f.id,input());let calls=0;
 const c=new api.WrongQuestionNotebookController(h.store,{async pick(){return null},async remove(){},changed(){},async planReview(){calls++;return [q.id]}});
 await c.openFolder(f.id);const original=h.store.listFolders.bind(h.store);let release,entered;
 const reading=new Promise(r=>{entered=r});h.store.listFolders=async()=>{entered();await new Promise(r=>{release=r});return original()};
 const pending=c.startSmartReview(1);await reading;c.cancelSmartReview();release();
 assert.equal(await pending,false);assert.equal(calls,0);assert.equal(c.snapshot().route,'folder');await c.close();
 }finally{h.db.close();}
});

test('answer draft service serializes changes, freezes images, retries failures and resets only after submission',async()=>{
  assert.equal(typeof api.WrongQuestionAnswerDraftService,'function');
  const writes=[];let release;let blocked=true;let fail=false;
  const service=new api.WrongQuestionAnswerDraftService(async(id,content)=>{
    if(blocked){blocked=false;await new Promise(resolve=>{release=resolve})}
    if(fail)throw Error('disk full');writes.push([id,content]);
  },()=>{});
  service.bind('q1',{text:'',images:[]});
  const images=['file:///private/a.png'];service.change({text:'a',images});images.push('must not leak');
  service.change({text:'abc',images:[]});release();assert.equal(await service.flush(),true);
  assert.deepEqual(writes,[['q1',{text:'a',images:['file:///private/a.png']}],['q1',{text:'abc',images:[]}]]);
  fail=true;service.change({text:'failed',images:[]});assert.equal(await service.flush(),false);
  assert.equal(service.status,'error');assert.equal(service.dirty(),true);
  assert.throws(()=>service.bind('q2',{text:'',images:[]}),/尚未保存/);
  fail=false;assert.equal(await service.flush(),true);service.acceptSubmission();
  assert.equal(service.dirty(),false);assert.deepEqual(service.content,{text:'',images:[]});
  service.bind('q2',{text:'原草稿',images:[]});service.change({text:'第二题',images:[]});await service.flush();
  assert.deepEqual(writes.at(-1),['q2',{text:'第二题',images:[]}]);
});

test('last answer and reference fold independently but share peek permission and answered state',()=>{
  const study=new api.WrongQuestionStudyService();assert.equal(typeof study.requestLastAnswer,'function');
  assert.equal(study.requestLastAnswer(),'confirm');assert.equal(study.lastAnswerOpen,false);
  study.confirmPeek('lastAnswer');assert.equal(study.lastAnswerOpen,true);assert.equal(study.answerOpen,false);
  assert.equal(study.requestAnswer(),'changed');assert.equal(study.answerOpen,true);
  study.requestLastAnswer();assert.equal(study.lastAnswerOpen,false);assert.equal(study.answerOpen,true);
  study.reset();assert.equal(study.lastAnswerOpen,false);assert.equal(study.requestAnswer(),'confirm');
  study.acceptSubmission();assert.equal(study.requestLastAnswer(),'changed');assert.equal(study.lastAnswerOpen,true);
});

test('controller persists each answer change across instances and updates last wrong answer only after grading wrong',async()=>{
  const h=await harness();try{
    const f=await h.store.createFolder('数学');const q=await h.store.createQuestion(f.id,{...input(),initialAnswer:{text:'原错误回答',images:[]}});
    const ports={async pick(){return 'file:///private/wrong-question-images/draft.png'},async remove(){assert.fail('persisted draft must not be removed')},changed(){}};
    const a=new api.WrongQuestionNotebookController(h.store,ports);await a.openFolder(f.id);await a.openQuestion(q.id);
    assert.deepEqual(a.snapshot().lastAnswer,{text:'原错误回答',images:[]});
    a.changeAnswer('输入到一半');await a.pick(false,true);assert.equal(await a.flushAnswer(),true);await a.close();
    const b=new api.WrongQuestionNotebookController(h.store,ports);await b.openFolder(f.id);await b.openQuestion(q.id);
    assert.equal(b.snapshot().answerText,'输入到一半');assert.equal(b.snapshot().answerImages.length,1);
    assert.equal(b.snapshot().answered,false);b.requestLastAnswer();assert.equal(b.snapshot().confirmAnswer,true);
    b.confirmPeek();assert.equal(b.snapshot().lastAnswerOpen,true);assert.equal(b.snapshot().answerOpen,false);
    assert.equal(await b.submit(),true);assert.equal(b.snapshot().lastAnswer.text,'原错误回答');await b.grade(false);
    assert.equal(b.snapshot().lastAnswer.text,'输入到一半');
    assert.equal(b.snapshot().answerText,'');assert.deepEqual(b.snapshot().answerImages,[]);
    assert.deepEqual(await h.store.readAnswerDraft(q.id),{text:'',images:[]});
    b.closeGrading();b.changeAnswer('下一次未提交内容');await b.flushAnswer();
    assert.equal(b.snapshot().lastAnswer.text,'输入到一半');await b.close();
    assert.equal((await h.store.readAnswerDraft(q.id)).text,'下一次未提交内容');
  }finally{h.db.close();}
});

test('draft write failure blocks leaving and submission without replacing the previous answer',async()=>{
  const h=await harness();try{
    const f=await h.store.createFolder('数学');const q=await h.store.createQuestion(f.id,input());
    const original=await h.store.submitAnswer(q.id,{text:'原提交',images:[]},1000);await h.store.gradeAnswer(original.id,false);
    const c=new api.WrongQuestionNotebookController(h.store,{async pick(){return null},async remove(){},changed(){}});
    await c.openFolder(f.id);await c.openQuestion(q.id);
    h.p.fail=s=>s.startsWith('INSERT OR REPLACE INTO wrong_answer_drafts');c.changeAnswer('新草稿');
    assert.equal(await c.submit(),false);assert.equal(c.snapshot().route,'detail');assert.equal(c.snapshot().answerSaveStatus,'error');
    assert.equal(c.snapshot().lastAnswer.text,'原提交');assert.equal(c.snapshot().answerText,'新草稿');
    h.p.fail=undefined;assert.equal(await c.flushAnswer(),true);assert.equal(await c.submit(),true);
    assert.equal(c.snapshot().lastAnswer.text,'原提交');await c.grade(false);assert.equal(c.snapshot().lastAnswer.text,'新草稿');
  }finally{h.db.close();}
});

test('folder identifiers recycle as a persistent stack and renaming preserves question membership',async()=>{
  const dir=await mkdtemp(join(tmpdir(),'wrong-folders-'));let h;
  try{
    h=await harness(join(dir,'db'));const a=await h.store.createFolder('数学');const b=await h.store.createFolder('英语');
    const c=await h.store.createFolder('物理');assert.deepEqual([a.id,b.id,c.id],[1,2,3]);
    const q=await h.store.createQuestion(a.id,input());await h.store.renameFolder(a.id,'高等数学');
    assert.equal((await h.store.readQuestion(q.id)).folderId,1);
    await h.store.deleteFolder(b.id);await h.store.deleteFolder(c.id);h.db.close();h=await harness(join(dir,'db'));
    assert.equal((await h.store.createFolder('化学')).id,3);assert.equal((await h.store.createFolder('历史')).id,2);
    assert.equal((await h.store.createFolder('地理')).id,4);
    assert.equal((await h.store.listFolders())[0].name,'高等数学');
  } finally {h?.db.close();await rm(dir,{recursive:true,force:true});}
});

for(const [kind,content] of [['text',{text:'只有文字',images:[]}],['image',{text:'',images:['file:///private/a.png']}],
  ['mixed',{text:'图文',images:['file:///private/b.jpg','file:///private/c.jpg']}]]){
  test(kind+' wrong question fields and sort preference survive disk reopen',async()=>{
    const dir=await mkdtemp(join(tmpdir(),'wrong-content-'));let h;
    try{
      h=await harness(join(dir,'db'));const f=await h.store.createFolder('数学');
      const q=await h.store.createQuestion(f.id,{...input(),content});await h.store.saveSort(f.id,'uploadedAt',false);
      assert.equal(q.lastAnsweredAt,null);assert.equal(q.lastWrongAt,null);assert.equal(q._if_answered,false);
      h.db.close();h=await harness(join(dir,'db'));
      assert.deepEqual(await h.store.readQuestion(q.id),q);const folder=(await h.store.listFolders())[0];
      assert.equal(folder.sortType,'uploadedAt');assert.equal(folder.ascending,false);
    }finally{h?.db.close();await rm(dir,{recursive:true,force:true});}
  });
}

test('empty content cannot be saved and a failed insert does not damage prior questions',async()=>{
  const h=await harness();try{
    const f=await h.store.createFolder('数学');
    for(const content of [{text:' \n',images:[]},{text:'',images:[' ']}])await assert.rejects(h.store.createQuestion(f.id,{...input(),content}));
    const a=await h.store.createQuestion(f.id,input('原题'));h.p.fail=s=>s.startsWith('INSERT INTO wrong_questions');
    await assert.rejects(h.store.createQuestion(f.id,input('失败题')),/write failed/);h.p.fail=undefined;
    assert.deepEqual((await h.store.listQuestions(f.id)).map(q=>q.id),[a.id]);
  }finally{h.db.close();}
});

test('sorting uses null first ascending, null last descending and remembers each folder choice',async()=>{
  const h=await harness();try{
    const f=await h.store.createFolder('数学');const a=await h.store.createQuestion(f.id,input('未做'));
    const b=await h.store.createQuestion(f.id,input('已做'));await h.store.submitAnswer(b.id,{text:'回答',images:[]},1000);
    assert.deepEqual((await h.store.listQuestions(f.id)).map(q=>q.title),['未做','已做']);
    await h.store.saveSort(f.id,'lastAnsweredAt',false);
    assert.deepEqual((await h.store.listQuestions(f.id)).map(q=>q.title),['已做','未做']);
    assert.equal((await h.store.readQuestion(a.id)).lastAnsweredAt,null);
  }finally{h.db.close();}
});

test('delete cascades questions and answers, queues only their images, and clear resets identifiers',async()=>{
  const h=await harness();try{
    const f=await h.store.createFolder('数学');const other=await h.store.createFolder('英语');
    const q=await h.store.createQuestion(f.id,input('图片题','',['file:///private/question.jpg']));
    await h.store.submitAnswer(q.id,{text:'',images:['file:///private/answer.jpg']},1000);
    const keep=await h.store.createQuestion(other.id,input('保留'));
    await h.store.deleteFolder(f.id);assert.equal(await h.store.readQuestion(q.id),undefined);
    assert.equal((await h.store.readQuestion(keep.id)).title,'保留');
    assert.equal(h.db.prepare('select count(*) n from wrong_attempts').get().n,0);
    assert.deepEqual((await h.store.listCleanup()).sort(),['file:///private/answer.jpg','file:///private/question.jpg']);
    await h.store.ackCleanup('file:///private/answer.jpg');assert.deepEqual(await h.store.listCleanup(),['file:///private/question.jpg']);
    await h.store.clearFolders();assert.deepEqual(await h.store.listFolders(),[]);assert.equal((await h.store.createFolder('新学期')).id,1);
  }finally{h.db.close();}
});

test('folder deletion rollback preserves data and never recycles a still-used identifier',async()=>{
  const h=await harness();try{
    const f=await h.store.createFolder('数学');const q=await h.store.createQuestion(f.id,input());
    h.p.fail=s=>s.startsWith('DELETE FROM wrong_folders');await assert.rejects(h.store.deleteFolder(f.id),/write failed/);h.p.fail=undefined;
    assert.equal((await h.store.readQuestion(q.id)).title,'题目');assert.equal((await h.store.createFolder('物理')).id,2);
  }finally{h.db.close();}
});

test('submit and self grade update distinct clocks, prevent duplicate grading and reset open flag',async()=>{
  const h=await harness();try{
    const f=await h.store.createFolder('数学');const q=await h.store.createQuestion(f.id,input());
    await assert.rejects(h.store.submitAnswer(q.id,{text:' ',images:[]},100));
    const attempt=await h.store.submitAnswer(q.id,{text:'x=2',images:[]},1000);
    let saved=await h.store.readQuestion(q.id);assert.equal(saved.lastAnsweredAt,1000);assert.equal(saved.lastWrongAt,null);assert.equal(saved._if_answered,true);
    saved=await h.store.gradeAnswer(attempt.id,false,1100);assert.equal(saved.lastWrongAt,1100);assert.equal(saved.review.repetitions,0);
    await assert.rejects(h.store.gradeAnswer(attempt.id,true,1200),/已批改/);
    saved=await h.store.openQuestion(q.id);assert.equal(saved._if_answered,false);assert.equal(saved.lastWrongAt,1100);
  }finally{h.db.close();}
});

test('answer and notes expansion stay independent, with peek permission scoped to one opening',()=>{
  assert.equal(typeof api.WrongQuestionStudyService,'function');const s=new api.WrongQuestionStudyService();
  assert.equal(s.requestAnswer(),'confirm');s.toggleNotes();assert.equal(s.notesOpen,true);assert.equal(s.requestAnswer(),'confirm');
  s.confirmPeek();assert.equal(s.answerOpen,true);s.requestAnswer();assert.equal(s.answerOpen,false);
  assert.equal(s.requestAnswer(),'changed');s.reset();assert.equal(s.notesOpen,false);assert.equal(s.requestAnswer(),'confirm');
  s.acceptSubmission();assert.equal(s.answered,true);assert.equal(s.answerOpen,true);s.requestAnswer();assert.equal(s.requestAnswer(),'changed');
});

test('SM-2 mapping grows 1, 6, 15 day intervals, lowers ease on error and does not grow on same-day relearning',()=>{
  assert.equal(typeof api.scheduleWrongQuestionReview,'function');let state={ease:2.5,repetitions:0,intervalDays:0,dueAt:0,wrongCount:0,lastGradedAt:null};
  state=api.scheduleWrongQuestionReview(state,true,1000);assert.equal(state.intervalDays,1);
  state=api.scheduleWrongQuestionReview(state,true,86401000);assert.equal(state.intervalDays,6);
  state=api.scheduleWrongQuestionReview(state,true,7*86400000+1000);assert.equal(state.intervalDays,15);
  const failed=api.scheduleWrongQuestionReview(state,false,23*86400000);assert.equal(failed.intervalDays,1);assert.equal(failed.repetitions,0);assert.ok(failed.ease<2.5);
  const relearned=api.scheduleWrongQuestionReview(failed,true,23*86400000+1000);assert.equal(relearned.intervalDays,1);assert.equal(relearned.dueAt,failed.dueAt);
});

test('root back only backgrounds on a second press strictly within two seconds and reset disarms it',()=>{
  assert.equal(typeof api.RootBackService,'function');const b=new api.RootBackService();
  assert.equal(b.press(1000),'prompt');assert.equal(b.press(2999),'background');
  assert.equal(b.press(5000),'prompt');assert.equal(b.press(7000),'prompt');
  b.reset();assert.equal(b.press(7001),'prompt');
});

test('controller navigates to independent child routes, saves drafts and resets answer permission on reopen',async()=>{
 const h=await harness();try{
 assert.equal(typeof api.WrongQuestionNotebookController,'function');
 const c=new api.WrongQuestionNotebookController(h.store,{async pick(){return null},async remove(){},changed(){}});
 await c.load();await c.createFolder('数学');assert.equal(c.snapshot().route,'root');
 await c.openFolder(c.snapshot().folders[0].id);c.beginCreate();assert.equal(c.snapshot().route,'create');
 c.draftTitle='方程';c.draftText='x+1=2';c.draftAnswer='x=1';await c.saveDraft();assert.equal(c.snapshot().route,'folder');
 await c.openQuestion(c.snapshot().questions[0].id);assert.equal(c.snapshot().route,'detail');c.requestAnswer();assert.equal(c.snapshot().confirmAnswer,true);
 c.confirmPeek();assert.equal(c.snapshot().answerOpen,true);assert.equal(c.back(),true);await c.openQuestion(c.snapshot().questions[0].id);
 assert.equal(c.snapshot().answerOpen,false);c.requestAnswer();assert.equal(c.snapshot().confirmAnswer,true);
 assert.equal(c.back(),true);assert.equal(c.snapshot().route,'folder');assert.equal(c.back(),true);assert.equal(c.snapshot().route,'root');assert.equal(c.back(),false);
 }finally{h.db.close()}
});

test('review includes future questions in a fixed order and wrong grading never duplicates the round',async()=>{
 const h=await harness();try{
 assert.equal(typeof api.WrongQuestionNotebookController,'function');const c=new api.WrongQuestionNotebookController(h.store,{async pick(){return null},async remove(){},changed(){}});
 const f=await h.store.createFolder('数学');const a=await h.store.createQuestion(f.id,input('A'));const b=await h.store.createQuestion(f.id,input('B'));
 h.db.prepare('UPDATE wrong_questions SET due_at=? WHERE id=?').run(Date.now()+864000000,b.id);
 await c.openFolder(f.id);await c.startReview();assert.equal(c.snapshot().reviewTotal,2);assert.equal(c.snapshot().reviewPage,1);
 c.answerText='错解';await c.submit();await c.grade(false);assert.equal(c.snapshot().reviewTotal,2);
 await c.nextReview();assert.equal(c.snapshot().question.id,b.id);assert.equal(c.snapshot().reviewPage,2);assert.equal(c.snapshot().answerOpen,false);
 assert.equal(await c.nextReview(),false);assert.equal(c.snapshot().question.id,b.id);
 await c.jumpReview(1);assert.equal(c.snapshot().question.id,a.id);assert.equal(c.snapshot().reviewTotal,2);
 }finally{h.db.close()}
});

test('AI reserved local API persists plain text and rejects an unmanaged image without inserting',async()=>{
 const h=await harness();try{
 const f=await h.store.createFolder('数学');const saved=await api.saveAIWrongQuestion(h.store,f.id,input('AI题目'));
 assert.equal((await h.store.readQuestion(saved.id)).title,'AI题目');
 await assert.rejects(api.saveAIWrongQuestion(h.store,f.id,input('非法图片','',['https://example.com/a.jpg'])),/私有目录/);
 await assert.rejects(api.saveAIWrongQuestion(h.store,f.id,{...input('非法参考图'),answerImages:['file:///gallery/original.jpg']}),/私有目录/);
 await assert.rejects(api.saveAIWrongQuestion(h.store,f.id,{...input('非法原回答图'),initialAnswer:{text:'回答',images:['file:///gallery/original.jpg']}}),/私有目录/);
 assert.equal((await h.store.listQuestions(f.id)).length,1);
 }finally{h.db.close()}
});

test('Chaoxing folders appear only after a valid import, retain renamed identity, deduplicate and clear with all data',async()=>{
 const h=await harness();try{
 assert.equal(typeof h.store.importChaoxingQuestions,'function');
 await assert.rejects(h.store.importChaoxingQuestions('数学','cx:account:course:class',[{...input(),content:{text:'',images:[]},sourceKey:'cx:account:course:class:work:q'}]));
 assert.deepEqual(await h.store.listFolders(),[]);
 const result=await h.store.importChaoxingQuestions('数学','cx:account:course:class',[{...input(),sourceKey:'cx:account:course:class:work:q'}]);
 assert.equal(result.imported,1);const folder=(await h.store.listFolders())[0];assert.equal(folder.source,'chaoxing');
 await h.store.renameFolder(folder.id,'我的高数');await assert.rejects(h.store.deleteFolder(folder.id),/清空/);
 const repeat=await h.store.importChaoxingQuestions('站点原名','cx:account:course:class',[{...input(),sourceKey:'cx:account:course:class:work:q'}]);
 assert.equal(repeat.imported,0);assert.equal((await h.store.listFolders())[0].name,'我的高数');
 await h.store.clearFolders();assert.deepEqual(await h.store.listFolders(),[]);
 }finally{h.db.close()}
});

test('Chaoxing import downloads only confirmed wrong questions and cleans copied images when saving fails',async()=>{
 const h=await harness();try{
 assert.equal(typeof api.importChaoxingWrongQuestions,'function');
 const page={url:'https://mooc1.chaoxing.com/mooc-ans/work/view',account:'7',course:'10',clazz:'20',work:'30',graded:true,issues:[],
  questions:[{key:'q1',title:'图片错题',content:{text:'题干',images:['https://p.ananas.chaoxing.com/a.png']},answer:'A',notes:''}]};
 const deleted=[];h.p.fail=s=>s.startsWith('INSERT INTO wrong_questions');
 await assert.rejects(api.importChaoxingWrongQuestions(h.store,page,'数学',async()=> 'file:///private/wrong-question-images/a.png',async p=>deleted.push(p)),/write failed/);
 assert.deepEqual(deleted,['file:///private/wrong-question-images/a.png']);assert.deepEqual(await h.store.listFolders(),[]);
 h.p.fail=undefined;const result=await api.importChaoxingWrongQuestions(h.store,page,'数学',async()=> 'file:///private/wrong-question-images/a.png',async()=>{});
 assert.equal(result.imported,1);page.graded=false;await assert.rejects(api.importChaoxingWrongQuestions(h.store,page,'数学',async()=>{assert.fail()},async()=>{}),/批改/);
 }finally{h.db.close()}
});

test('shared managed image is retained while a question or answer in another folder still references it',async()=>{
 const h=await harness();try{
 const a=await h.store.createFolder('A');const b=await h.store.createFolder('B');const image='file:///private/wrong-question-images/shared.jpg';
 await h.store.createQuestion(a.id,input('A','',[image]));const q=await h.store.createQuestion(b.id,input('B','',[image]));
 await h.store.submitAnswer(q.id,{text:'回答',images:[image]});await h.store.deleteFolder(a.id);const removed=[];
 await api.drainWrongQuestionImages(h.store,async p=>removed.push(p));assert.deepEqual(removed,[]);
 await h.store.deleteFolder(b.id);await api.drainWrongQuestionImages(h.store,async p=>removed.push(p));assert.deepEqual(removed,[image]);
 }finally{h.db.close()}
});
test('real cleanup queue retains failed removals for retry and never deletes an external photo',async()=>{
 const h=await harness();try{
 const a='file:///private/wrong-question-images/a.jpg',b='file:///private/wrong-question-images/b.jpg';await h.store.queueCleanup([a,b]);const removed=[];let fail=true;
 const remove=async p=>{if(p===b&&fail)throw Error('busy');removed.push(p)};
 assert.equal(await api.drainWrongQuestionImages(h.store,remove),1);assert.deepEqual(await h.store.listCleanup(),[b]);
 fail=false;assert.equal(await api.drainWrongQuestionImages(h.store,remove),0);assert.deepEqual(removed,[a,b]);
 await h.store.queueCleanup(['file:///gallery/original.jpg']);assert.equal(await api.drainWrongQuestionImages(h.store,async()=>assert.fail('outside image root')),1);
 }finally{h.db.close()}
});
test('submitting without grading updates the parent card time and order immediately',async()=>{
 const h=await harness();try{
 const f=await h.store.createFolder('数学');const q=await h.store.createQuestion(f.id,input());
 const c=new api.WrongQuestionNotebookController(h.store,{async pick(){return null},async remove(){},changed(){}});await c.openFolder(f.id);await c.openQuestion(q.id);
 c.answerText='答题';await c.submit();c.closeGrading();c.back();assert.ok(c.snapshot().questions[0].lastAnsweredAt>0);
 }finally{h.db.close()}
});
test('back collapses half-screen input without discarding draft',async()=>{
 const h=await harness();try{
 const f=await h.store.createFolder('数学');await h.store.createQuestion(f.id,input());const removed=[];
 const c=new api.WrongQuestionNotebookController(h.store,{async pick(){return 'file:///private/wrong-question-images/unsaved.jpg'},async remove(p){removed.push(p)},changed(){}});
 await c.openFolder(f.id);await c.startReview();c.answerText='草稿';c.expandedInput=true;c.back();assert.equal(c.snapshot().route,'detail');assert.equal(c.snapshot().expandedInput,false);assert.equal(c.snapshot().answerText,'草稿');
 }finally{h.db.close()}
});
test('review paging keeps round photos only until exit, without creating ordinary detail drafts',async()=>{
 const h=await harness();try{
 const f=await h.store.createFolder('数学');const a=await h.store.createQuestion(f.id,input('A'));const b=await h.store.createQuestion(f.id,input('B'));const removed=[];
 h.db.prepare('UPDATE wrong_questions SET due_at=100 WHERE id=?').run(a.id);h.db.prepare('UPDATE wrong_questions SET due_at=200 WHERE id=?').run(b.id);
 const c=new api.WrongQuestionNotebookController(h.store,{async pick(){return 'file:///private/wrong-question-images/unused.jpg'},async remove(p){removed.push(p)},changed(){}});
 await c.openFolder(f.id);await c.startReview();c.answerText='草稿';await c.pick(false,true);await c.nextReview();
 assert.deepEqual(removed,[]);assert.equal(c.snapshot().question.id,b.id);
 await c.jumpReview(1);assert.equal(c.snapshot().answerText,'草稿');assert.deepEqual(c.snapshot().answerImages,['file:///private/wrong-question-images/unused.jpg']);
 await c.finishReview('exit');await c.load();
 assert.deepEqual(removed,['file:///private/wrong-question-images/unused.jpg']);
 assert.deepEqual(await h.store.readAnswerDraft(a.id),{text:'',images:[]});
 await h.store.deleteQuestion(f.id,a.id);await api.drainWrongQuestionImages(h.store,async p=>removed.push(p));
 assert.deepEqual(removed,['file:///private/wrong-question-images/unused.jpg']);
 }finally{h.db.close()}
});
test('controller snapshot supplies due count and next due timestamp to any UI',async()=>{
 const h=await harness();try{
 const f=await h.store.createFolder('数学');const q=await h.store.createQuestion(f.id,input());const c=new api.WrongQuestionNotebookController(h.store,{async pick(){return null},async remove(){},changed(){}});
 await c.openFolder(f.id);assert.equal(c.snapshot().dueCount,1);assert.equal(c.snapshot().nextDueAt,q.review.dueAt);
 }finally{h.db.close()}
});
test('duplicate remote question nodes download their image only once',async()=>{
 const h=await harness();try{
 const question={key:'q',title:'错题',content:{text:'题干',images:['https://p.ananas.chaoxing.com/a.png']},answer:'A',notes:''};let downloads=0;
 const page={url:'https://mooc1.chaoxing.com/work/view',account:'7',course:'10',clazz:'20',work:'30',graded:true,issues:[],questions:[question,question]};
 const result=await api.importChaoxingWrongQuestions(h.store,page,'数学',async()=>{downloads++;return 'file:///private/wrong-question-images/a.jpg'},async()=>{});
 assert.equal(result.imported,1);assert.equal(downloads,1);
 }finally{h.db.close()}
});

test('example seed adds six varied questions once, keeps user folders and stays cleared after disk reopen',async()=>{
 const dir=await mkdtemp(join(tmpdir(),'wrong-examples-'));let h;
 try{
 h=await harness(join(dir,'db'));await h.store.createFolder('我的科目');
 assert.equal(typeof api.createWrongQuestionExamples,'function');
 const image='file:///private/wrong-question-images/image-demo.png';const examples=api.createWrongQuestionExamples(image,Date.now());
 assert.equal(examples.length,3);assert.equal(examples.reduce((n,f)=>n+f.questions.length,0),6);
 assert.equal(await h.store.seedExamplesIfNeeded(examples),true);
 const folders=await h.store.listFolders();assert.equal(folders.length,4);assert.equal(folders[0].name,'我的科目');
 const questions=(await Promise.all(folders.slice(1).map(f=>h.store.listQuestions(f.id)))).flat();
 assert.equal(questions.length,6);assert.ok(questions.some(q=>!q.content.text&&q.content.images.length));
 assert.ok(questions.some(q=>q.content.text&&q.content.images.length));assert.ok(questions.some(q=>!q.content.images.length));
 assert.ok(questions.some(q=>q.lastAnsweredAt===null));assert.ok(questions.some(q=>q.lastWrongAt!==null));
 assert.ok(questions.every(q=>q.review.dueAt<=Date.now()));
 assert.equal(await h.store.seedExamplesIfNeeded(examples),false);
 await h.store.clearFolders();assert.deepEqual(await h.store.listFolders(),[]);assert.ok((await h.store.listCleanup()).includes(image));
 h.db.close();h=await harness(join(dir,'db'));assert.equal(await h.store.needsExampleSeed(),false);
 assert.equal(await h.store.seedExamplesIfNeeded(examples),false);assert.deepEqual(await h.store.listFolders(),[]);
 }finally{h?.db.close();await rm(dir,{recursive:true,force:true})}
});

test('example seed is atomic and retryable, and concurrent starts cannot create duplicates',async()=>{
 const h=await harness();try{
 assert.equal(typeof api.createWrongQuestionExamples,'function');const examples=api.createWrongQuestionExamples('file:///private/wrong-question-images/image-demo.png',Date.now());
 h.p.fail=s=>s.startsWith('INSERT INTO wrong_questions');await assert.rejects(h.store.seedExamplesIfNeeded(examples),/write failed/);h.p.fail=undefined;
 assert.deepEqual(await h.store.listFolders(),[]);assert.equal(await h.store.needsExampleSeed(),true);
 const results=await Promise.all([h.store.seedExamplesIfNeeded(examples),h.store.seedExamplesIfNeeded(examples)]);
 assert.deepEqual(results,[true,false]);assert.deepEqual((await h.store.listFolders()).map(f=>f.id),[1,2,3]);
 }finally{h.db.close()}
});

test('explicit clear before first example seed records the choice and does not repopulate',async()=>{
 const h=await harness();try{
 await h.store.clearFolders();assert.equal(typeof h.store.needsExampleSeed,'function');assert.equal(await h.store.needsExampleSeed(),false);
 }finally{h.db.close()}
});

test('sort direction toggles from the current persisted state and leaves selected time type unchanged',async()=>{
 const h=await harness();try{
 const f=await h.store.createFolder('数学');const c=new api.WrongQuestionNotebookController(h.store,{async pick(){return null},async remove(){},changed(){}});
 await c.openFolder(f.id);await c.saveSort('lastWrongAt',true);
 assert.equal(typeof c.toggleSortDirection,'function');await c.toggleSortDirection();assert.equal(c.snapshot().folder.ascending,false);
 assert.equal(c.snapshot().folder.sortType,'lastWrongAt');assert.equal((await h.store.listFolders())[0].ascending,false);
 await c.toggleSortDirection();assert.equal(c.snapshot().folder.ascending,true);assert.equal(c.snapshot().folder.sortType,'lastWrongAt');
 }finally{h.db.close()}
});

test('successful submit opens grading with an immutable answer comparison and can resume after dismissing',async()=>{
 const h=await harness();try{
 const f=await h.store.createFolder('数学');const q=await h.store.createQuestion(f.id,input());
 const c=new api.WrongQuestionNotebookController(h.store,{async pick(){return null},async remove(){},changed(){}});
 await c.openFolder(f.id);await c.openQuestion(q.id);c.answerText='我的解题过程';c.answerImages=['file:///private/wrong-question-images/answer.png'];
 assert.equal(await c.submit(),true);assert.equal(c.snapshot().gradingOpen,true);
 assert.deepEqual(c.snapshot().submittedAnswer,{text:'我的解题过程',images:['file:///private/wrong-question-images/answer.png']});
 assert.equal(c.snapshot().question.answer,'x = 1');assert.equal(c.snapshot().answerOpen,true);
 c.closeGrading();assert.equal(c.snapshot().gradingOpen,false);assert.equal(c.snapshot().canGrade,true);
 c.answerText='尚未提交的新草稿';c.openGrading();assert.equal(c.snapshot().gradingOpen,true);
 assert.equal(c.snapshot().submittedAnswer.text,'我的解题过程');
 await c.grade(false);assert.equal(c.snapshot().gradeResult,'wrong');assert.equal(c.snapshot().gradingOpen,true);assert.equal(c.snapshot().canGrade,false);
 assert.equal(c.back(),true);assert.equal(c.snapshot().gradingOpen,false);assert.equal(c.snapshot().route,'detail');
 }finally{h.db.close()}
});
test('failed submit keeps text and image draft and never opens successful-submission grading',async()=>{
 const h=await harness();try{
 const f=await h.store.createFolder('数学');const q=await h.store.createQuestion(f.id,input());
 const c=new api.WrongQuestionNotebookController(h.store,{async pick(){return null},async remove(){},changed(){}});
 await c.openFolder(f.id);await c.openQuestion(q.id);c.answerText='保留草稿';c.answerImages=['file:///private/wrong-question-images/answer.png'];
 h.p.fail=s=>s.startsWith('INSERT INTO wrong_attempts');assert.equal(await c.submit(),false);h.p.fail=undefined;
 assert.equal(c.snapshot().gradingOpen,false);assert.equal(c.snapshot().answered,false);assert.equal(c.snapshot().answerText,'保留草稿');
 assert.deepEqual(c.snapshot().answerImages,['file:///private/wrong-question-images/answer.png']);assert.match(c.snapshot().error,/write failed/);
 }finally{h.db.close()}
});

test('committed submission still opens comparison when optional list refresh fails',async()=>{
 const h=await harness();try{
 const f=await h.store.createFolder('数学');const q=await h.store.createQuestion(f.id,input());
 const c=new api.WrongQuestionNotebookController(h.store,{async pick(){return null},async remove(){},changed(){}});
 await c.openFolder(f.id);await c.openQuestion(q.id);c.answerText='已保存的解答';c.answerImages=['file:///private/wrong-question-images/saved.png'];
 const original=h.store.listFolders.bind(h.store);h.store.listFolders=async()=>{throw Error('read failed')};
 assert.equal(await c.submit(),true);assert.equal(c.snapshot().gradingOpen,true);assert.equal(c.snapshot().answered,true);
 assert.deepEqual(c.snapshot().submittedAnswer,{text:'已保存的解答',images:['file:///private/wrong-question-images/saved.png']});
 assert.match(c.snapshot().error,/已保存/);assert.equal(h.db.prepare('SELECT COUNT(*) n FROM wrong_attempts').get().n,1);
 h.store.listFolders=original;await c.grade(true);assert.equal(c.snapshot().gradeResult,'correct');
 }finally{h.db.close()}
});
test('retrying a failed next-question read loads the same intended item rather than skipping it',async()=>{
 const h=await harness();try{
 const f=await h.store.createFolder('数学');const a=await h.store.createQuestion(f.id,input('A'));const b=await h.store.createQuestion(f.id,input('B'));const d=await h.store.createQuestion(f.id,input('C'));
 for(const [q,time] of [[a,100],[b,200],[d,300]])h.db.prepare('UPDATE wrong_questions SET due_at=? WHERE id=?').run(time,q.id);
 const c=new api.WrongQuestionNotebookController(h.store,{async pick(){return null},async remove(){},changed(){}});
 await c.openFolder(f.id);await c.startReview();assert.equal(c.snapshot().question.id,a.id);c.answerText='A的回答';await c.submit();await c.grade(true);
 const original=h.store.openQuestion.bind(h.store);let fail=true;h.store.openQuestion=async id=>{if(id===b.id&&fail){fail=false;throw Error('temporary read failure')}return original(id)};
 assert.equal(await c.nextReview(),false);assert.equal(c.snapshot().question.id,a.id);assert.equal(c.snapshot().gradingOpen,true);
 assert.equal(await c.nextReview(),true);assert.equal(c.snapshot().question.id,b.id);assert.equal(c.snapshot().gradingOpen,false);
 }finally{h.db.close()}
});

test('folder name validation treats whitespace as empty and is shared by creation and rename',()=>{
 assert.equal(api.wrongQuestionFolderNameError(' \n\t'),'请填写错题夹名称');
 assert.equal(api.wrongQuestionFolderNameError(' 数学 '),'');
});

test('notes update survives reopen without changing submission clocks, answer, or SM-2 state',async()=>{
 const dir=await mkdtemp(join(tmpdir(),'wrong-notes-'));let h;
 try{h=await harness(join(dir,'db'));const f=await h.store.createFolder('数学');const q=await h.store.createQuestion(f.id,input());
 await h.store.updateNotes(q.id,' 新备注\n换行 ');h.db.close();h=await harness(join(dir,'db'));
 assert.deepEqual(await h.store.readQuestion(q.id),{...q,notes:' 新备注\n换行 '});
 await h.store.updateNotes(q.id,'');assert.equal((await h.store.readQuestion(q.id)).notes,'');
 await assert.rejects(h.store.updateNotes('missing','备注'),/不存在/);
 }finally{h?.db.close();await rm(dir,{recursive:true,force:true})}
});

test('notes debounce writes only latest text, then flush catches edits during an in-flight save',async()=>{
 const writes=[];let release;let blocked=false;
 const n=new api.WrongQuestionNotesService(async(id,text)=>{writes.push([id,text]);if(blocked){blocked=false;await new Promise(r=>release=r)}},()=>{},15);
 n.bind('a','原文');n.change('一');n.change('二');await new Promise(r=>setTimeout(r,35));
 assert.deepEqual(writes,[['a','二']]);assert.equal(n.status,'saved');
 blocked=true;n.change('三');const saving=n.flush();await new Promise(r=>setTimeout(r,0));n.change('四');release();
 assert.equal(await saving,true);assert.deepEqual(writes,[['a','二'],['a','三'],['a','四']]);assert.equal(n.text,'四');assert.equal(n.status,'saved');
});

test('notes save failure retains the edited text and a later flush retries the same question',async()=>{
 let fail=true;const writes=[];const n=new api.WrongQuestionNotesService(async(id,text)=>{if(fail)throw Error('disk full');writes.push([id,text])},()=>{});
 n.bind('a','原文');n.change('保留');assert.equal(await n.flush(),false);assert.equal(n.text,'保留');assert.equal(n.status,'error');
 fail=false;assert.equal(await n.flush(),true);assert.equal(n.status,'saved');assert.deepEqual(writes,[['a','保留']]);
});

test('review skips freely without creating attempts and supports jumping back to ungraded submission',async()=>{
 const h=await harness();try{
 const f=await h.store.createFolder('数学');const a=await h.store.createQuestion(f.id,input('A'));const b=await h.store.createQuestion(f.id,input('B'));
 h.db.prepare('UPDATE wrong_questions SET due_at=100 WHERE id=?').run(a.id);h.db.prepare('UPDATE wrong_questions SET due_at=200 WHERE id=?').run(b.id);
 const c=new api.WrongQuestionNotebookController(h.store,{async pick(){return null},async remove(){},changed(){}});
 await c.openFolder(f.id);await c.startReview();assert.equal(await c.nextReview(),true);assert.equal(c.snapshot().question.id,b.id);
 assert.equal(h.db.prepare('SELECT COUNT(*) n FROM wrong_attempts').get().n,0);
 assert.equal(await c.jumpReview(0),false);assert.equal(await c.jumpReview(3),false);assert.equal(await c.jumpReview(1.5),false);
 assert.equal(c.snapshot().reviewPage,2);c.answerText='B的回答';await c.submit();
 const attempt=c.snapshot().submittedAnswer;await c.jumpReview(1);await c.jumpReview(2);
 assert.deepEqual(c.snapshot().submittedAnswer,attempt);assert.equal(c.snapshot().canGrade,true);assert.equal(c.snapshot().reviewPage,2);
 c.openGrading();await c.grade(true);assert.equal(c.snapshot().gradeResult,'correct');assert.equal(c.snapshot().reviewTotal,2);
 }finally{h.db.close()}
});

test('notes flush before paging and failed saves keep both text and current page for retry',async()=>{
 const h=await harness();try{
 const f=await h.store.createFolder('数学');const a=await h.store.createQuestion(f.id,input('A'));const b=await h.store.createQuestion(f.id,input('B'));
 h.db.prepare('UPDATE wrong_questions SET due_at=100 WHERE id=?').run(a.id);h.db.prepare('UPDATE wrong_questions SET due_at=200 WHERE id=?').run(b.id);
 const c=new api.WrongQuestionNotebookController(h.store,{async pick(){return null},async remove(){},changed(){}});
 await c.openFolder(f.id);await c.startReview();c.editNotes();c.changeNotes('回顾时修改');
 h.p.fail=s=>s.startsWith('UPDATE wrong_questions SET notes=');assert.equal(await c.nextReview(),false);
 assert.equal(c.snapshot().question.id,a.id);assert.equal(c.snapshot().notesText,'回顾时修改');assert.equal(c.snapshot().notesStatus,'error');
 h.p.fail=undefined;assert.equal(await c.nextReview(),true);assert.equal(c.snapshot().question.id,b.id);
 assert.equal((await h.store.readQuestion(a.id)).notes,'回顾时修改');await c.jumpReview(1);assert.equal(c.snapshot().notesText,'回顾时修改');
 }finally{h.db.close()}
});

test('back flushes edited notes in ordinary details before returning to folder',async()=>{
 const h=await harness();try{
 const f=await h.store.createFolder('数学');const q=await h.store.createQuestion(f.id,input());let changed=()=>{};
 const c=new api.WrongQuestionNotebookController(h.store,{async pick(){return null},async remove(){},changed(){changed()}});
 await c.openFolder(f.id);await c.openQuestion(q.id);c.editNotes();c.changeNotes('退出前补存');
 const returned=new Promise(resolve=>{changed=()=>{if(c.snapshot().route==='folder')resolve()}});c.back();await returned;
 assert.equal((await h.store.readQuestion(q.id)).notes,'退出前补存');
 }finally{h.db.close()}
});

test('review page UI resets the reading scroll only after a successful different-page load',async()=>{
 const screen=await readFile(new URL('../entry/src/main/ets/screens/WrongQuestionsScreen.ets',import.meta.url),'utf8');
 const start=screen.indexOf('  private async changeReviewPage(');assert.notEqual(start,-1,'screen needs a shared page-change operation');
 const end=screen.indexOf('\n  private ',start+5);const method=screen.slice(start,end);
 const {PagingUI}=await import('data:text/javascript;base64,'+Buffer.from(stripTypeScriptTypes('export class PagingUI {\n'+method+'\n}',{mode:'transform'})).toString('base64'));
 const ui=new PagingUI();const scrolls=[];let success=true;
 ui.view={reviewPage:1};ui.answerInputController={stopEditing(){}};ui.detailScroller={scrollTo(o){scrolls.push(o)}};
 ui.controller={async jumpReview(){return success}};
 assert.equal(await ui.changeReviewPage(2),true);assert.deepEqual(scrolls,[{xOffset:0,yOffset:0}]);
 success=false;assert.equal(await ui.changeReviewPage(3),false);assert.equal(scrolls.length,1);
 success=true;assert.equal(await ui.changeReviewPage(1),true);assert.equal(scrolls.length,1);
});

test('single-question deletion persists, removes all its attempts, and preserves shared images and the folder',async()=>{
 const dir=await mkdtemp(join(tmpdir(),'wrong-delete-'));let h;
 try{
 h=await harness(join(dir,'db'));const f=await h.store.createFolder('数学');const g=await h.store.createFolder('英语');
 const shared='file:///private/wrong-question-images/shared.png', own='file:///private/wrong-question-images/own.png', answer='file:///private/wrong-question-images/answer.png';
 const q=await h.store.createQuestion(f.id,input('要删除','题目',[shared,own]));const keep=await h.store.createQuestion(f.id,input('保留'));
 await h.store.createQuestion(g.id,input('共用图','题目',[shared]));await h.store.submitAnswer(q.id,{text:'回答一',images:[answer]});await h.store.submitAnswer(q.id,{text:'回答二',images:[]});
 await h.store.deleteQuestion(f.id,q.id);const removed=[];await api.drainWrongQuestionImages(h.store,async p=>removed.push(p));
 assert.deepEqual(removed.sort(),[own,answer].sort());assert.equal(h.db.prepare('SELECT COUNT(*) n FROM wrong_attempts WHERE question_id=?').get(q.id).n,0);
 h.db.close();h=await harness(join(dir,'db'));assert.equal(await h.store.readQuestion(q.id),undefined);
 assert.deepEqual((await h.store.listQuestions(f.id)).map(x=>x.id),[keep.id]);assert.equal((await h.store.listFolders()).find(x=>x.id===f.id).count,1);
 }finally{h?.db.close();await rm(dir,{recursive:true,force:true})}
});

test('single-question deletion rollback restores attempts and does not queue or remove any photos',async()=>{
 const h=await harness();try{
 const f=await h.store.createFolder('数学');const q=await h.store.createQuestion(f.id,input('原题','题目',['file:///private/wrong-question-images/q.png']));
 await h.store.submitAnswer(q.id,{text:'回答',images:['file:///private/wrong-question-images/a.png']});
 h.p.fail=s=>s.startsWith('DELETE FROM wrong_questions WHERE id=');await assert.rejects(h.store.deleteQuestion(f.id,q.id),/write failed/);h.p.fail=undefined;
 assert.equal((await h.store.readQuestion(q.id)).title,'原题');assert.equal(h.db.prepare('SELECT COUNT(*) n FROM wrong_attempts').get().n,1);assert.deepEqual(await h.store.listCleanup(),[]);
 }finally{h.db.close()}
});

test('single-question deletion rejects the wrong parent and allows individual imported questions',async()=>{
 const h=await harness();try{
 const f=await h.store.createFolder('数学');const g=await h.store.createFolder('英语');const q=await h.store.createQuestion(g.id,input());
 await assert.rejects(h.store.deleteQuestion(f.id,q.id),/不属于/);assert.ok(await h.store.readQuestion(q.id));
 await assert.rejects(h.store.deleteQuestion(g.id,'missing'),/不存在/);
 const result=await h.store.importChaoxingQuestions('物理','cx:course',[{...input(),sourceKey:'cx:course:work:q'}]);
 const imported=(await h.store.listQuestions(result.folderId))[0];await h.store.deleteQuestion(result.folderId,imported.id);
 assert.equal((await h.store.listQuestions(result.folderId)).length,0);assert.ok((await h.store.listFolders()).some(x=>x.id===result.folderId));
 }finally{h.db.close()}
});

test('controller single deletion updates list and count even if post-commit refresh fails',async()=>{
 const h=await harness();try{
 const f=await h.store.createFolder('数学');const q=await h.store.createQuestion(f.id,input());const keep=await h.store.createQuestion(f.id,input('保留'));
 const c=new api.WrongQuestionNotebookController(h.store,{async pick(){return null},async remove(){},changed(){}});await c.openFolder(f.id);
 const original=h.store.listFolders.bind(h.store);h.store.listFolders=async()=>{throw Error('temporary read failure')};
 assert.equal(await c.deleteQuestion(q.id),true);assert.equal(c.snapshot().route,'folder');assert.equal(c.snapshot().folder.count,1);
 assert.deepEqual(c.snapshot().questions.map(x=>x.id),[keep.id]);assert.equal(c.snapshot().folders.find(x=>x.id===f.id).count,1);assert.match(c.snapshot().error,/已删除/);
 h.store.listFolders=original;await c.startReview();assert.equal(c.snapshot().reviewTotal,1);assert.equal(c.snapshot().question.id,keep.id);
 }finally{h.db.close()}
});

test('question delete UI waits for explicit confirmation and backing out deletes nothing',async()=>{
 const screen=await readFile(new URL('../entry/src/main/ets/screens/WrongQuestionsScreen.ets',import.meta.url),'utf8');
 const methods=['requestQuestionDelete','goBack','closeDialog','acceptDialog'].map(name=>{
   const regex=new RegExp('  private (?:async )?'+name+'\\(');const found=regex.exec(screen);assert.ok(found,'missing UI method '+name);
   const start=found.index;const rest=screen.slice(start+5);const next=rest.search(/\n  (?:private |@Builder)/);return screen.slice(start,start+5+next);
 }).join('\n');
 const {DeleteUI}=await import('data:text/javascript;base64,'+Buffer.from(stripTypeScriptTypes('export class DeleteUI {\n'+methods+'\n}',{mode:'transform'})).toString('base64'));
 const ui=new DeleteUI();const deleted=[];ui.view={questions:[{id:'q',title:'目标题'}],confirmAnswer:false};ui.openDialog=type=>ui.dialog=type;
 ui.controller={async deleteQuestion(id){deleted.push(id);return true},snapshot(){return {error:''}},clearError(){},cancelPeek(){}};
 ui.requestQuestionDelete('q');assert.equal(ui.dialog,'delete-question');assert.deepEqual(deleted,[]);assert.equal(ui.goBack(),true);assert.equal(ui.dialog,'');assert.deepEqual(deleted,[]);
 ui.requestQuestionDelete('q');await ui.acceptDialog();assert.deepEqual(deleted,['q']);assert.equal(ui.dialog,'');
});


test('creation generates the full answer outside a transaction and successful answers are immutable',async()=>{
 const h=await harness();try{
  const folder=await h.store.createFolder('即时答案');let calls=0;
  h.store.setAnswerGenerator(async q=>{calls++;assert.equal(h.db.isTransaction,false);assert.equal(q.content.text,'2+2=?');return '正确结果：4\n解法：2与2相加得到4。';});
  const q=await h.store.createQuestion(folder.id,{title:'加法',content:{text:'2+2=?',images:[]},answer:'4',notes:'原备注'});
  assert.equal(calls,1);assert.match(q.analysis,/解法/);
  await h.store.saveAnalysis(q.id,'另一个答案');await h.store.updateNotes(q.id,'新备注');
  const saved=await h.store.readQuestion(q.id);assert.equal(saved.analysis,q.analysis);assert.equal(saved.notes,'新备注');
  await assert.rejects(h.store.updateContent(q.id,{text:'试图修改',images:[]},true),/已固定/);
  await h.store.updateContent(q.id,{text:'更新题面',images:[]});
  assert.equal((await h.store.readQuestion(q.id)).analysis,q.analysis);
  const controller=new api.WrongQuestionNotebookController(h.store,{async pick(){return null},async remove(){},changed(){}});
  await controller.load();await controller.openQuestion(q.id);controller.editContent('answer');assert.equal(controller.snapshot().referenceEditing,false);
  const cached={title:'已有答案',content:{text:'题干',images:[]},analysis:'创建时已提供的解法'};
  await h.store.createQuestion(folder.id,cached);assert.equal(calls,1);
 }finally{h.db.close()}
});

test('creation failure retains the question and a later successful supplement stays fixed',async()=>{
 const h=await harness();try{
  const folder=await h.store.createFolder('失败保留');h.store.setAnswerGenerator(async()=>{throw Error('network failure')});
  const q=await h.store.createQuestion(folder.id,{title:'保留',content:{text:'2+2=?',images:[]},answer:'4'});
  assert.equal(q.analysis,'');assert.equal((await h.store.listQuestions(folder.id)).length,1);
  await h.store.saveAnalysis(q.id,'完整解答');await h.store.saveAnalysis(q.id,'不应覆盖');
  assert.equal((await h.store.readQuestion(q.id)).analysis,'完整解答');
 }finally{h.db.close()}
});

test('import preparation stops on cancellation and preserves generated answers through work insertion',async()=>{
 const h=await harness();try{
  let calls=0,cancelled=false;h.store.setAnswerGenerator(async()=>{calls++;cancelled=true;return '生成解法'});
  const items=[{title:'题1',content:{text:'题1',images:[]},sourceKey:'cx:a:c:k:w:1'}, {title:'题2',content:{text:'题2',images:[]},sourceKey:'cx:a:c:k:w:2'}];
  await assert.rejects(h.store.prepareAnswers(items,()=>cancelled),/取消/);assert.equal(calls,1);assert.equal((await h.store.listFolders()).length,0);
  cancelled=false;h.store.setAnswerGenerator(async()=> '正确结果与完整解法');await h.store.prepareAnswers(items);
  const result=await h.store.importChaoxingWork('数学','cx:a:c:k','cx:a:c:k:w',items);
  const saved=await h.store.listQuestions(result.folderId);assert.equal(saved.length,2);assert.ok(saved.every(q=>q.analysis.includes('解法')));
 }finally{h.db.close()}
});


test('manual full answer edits autosave independently, survive navigation and are not overwritten by model generation',async()=>{
 const h=await harness();try{
  const f=await h.store.createFolder('可编辑答案');
  const q=await h.store.createQuestion(f.id,{title:'题',content:{text:'1+1=?',images:[]},answer:'2',analysis:'原完整解法',notes:'备注'});
  const c=new api.WrongQuestionNotebookController(h.store,{async pick(){return null},async remove(){},changed(){}});
  await c.load();await c.openFolder(f.id);await c.openQuestion(q.id);c.editFullAnswer();c.confirmPeek();
  c.changeFullAnswer(String.raw`结果：2，公式：\(1+1=2\)`);assert.equal(c.snapshot().fullAnswerStatus,'pending');
  assert.equal(await c.flushFullAnswer(),true);assert.equal(c.snapshot().fullAnswerStatus,'saved');
  let saved=await h.store.readQuestion(q.id);assert.match(saved.analysis,/1\+1=2/);assert.equal(saved.answer,saved.analysis);assert.equal(saved.notes,'备注');
  assert.equal(await c.generateAnalysis(async()=>{throw Error('must not regenerate')}),true);
  await c.openQuestion(q.id);assert.equal(c.snapshot().fullAnswerText,saved.analysis);assert.equal(c.snapshot().fullAnswerEditing,false);
  c.editFullAnswer();c.changeFullAnswer('离开时保存');assert.equal(c.back(),true);await new Promise(r=>setTimeout(r,10));
  assert.equal((await h.store.readQuestion(q.id)).analysis,'离开时保存');
 }finally{h.db.close()}
});

test('failed manual answer save retains edits and retries without affecting notes or practice drafts',async()=>{
 const h=await harness();try{
  const f=await h.store.createFolder('保存失败');const q=await h.store.createQuestion(f.id,{title:'题',content:{text:'题干',images:[]},analysis:'旧解法',notes:'原备注'});
  const c=new api.WrongQuestionNotebookController(h.store,{async pick(){return null},async remove(){},changed(){}});await c.load();await c.openQuestion(q.id);
  c.editFullAnswer();c.changeFullAnswer('用户修正解法');h.p.fail=sql=>sql.startsWith('UPDATE wrong_questions SET analysis=');
  assert.equal(await c.flushFullAnswer(),false);assert.equal(c.snapshot().fullAnswerStatus,'error');assert.equal(c.snapshot().fullAnswerText,'用户修正解法');
  assert.equal((await h.store.readQuestion(q.id)).analysis,'旧解法');h.p.fail=undefined;assert.equal(await c.flushFullAnswer(),true);
  assert.equal((await h.store.readQuestion(q.id)).analysis,'用户修正解法');assert.equal((await h.store.readQuestion(q.id)).notes,'原备注');
  c.changeFullAnswer('');await c.flushFullAnswer();assert.equal((await h.store.readQuestion(q.id)).analysis,'');assert.equal((await h.store.readQuestion(q.id)).answer,'');
 }finally{h.db.close()}
});
