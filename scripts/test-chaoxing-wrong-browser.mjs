import test,{before,after} from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {createRequire,stripTypeScriptTypes} from 'node:module';
import {join} from 'node:path';
const require=createRequire(import.meta.url);
let playwright;try{playwright=require('playwright')}catch{playwright=require(join(process.env.STUDYHELPER_TEST_NODE_MODULES||join(process.env.USERPROFILE,'.cache/codex-runtimes/codex-primary-runtime/dependencies/node/node_modules'),'playwright'))}
const source=(await Promise.all(['ChaoxingHomeworkService','ChaoxingWebSession','ChaoxingWrongQuestionService'].map(async name=>(await readFile(new URL('../entry/src/main/ets/services/'+name+'.ets',import.meta.url),'utf8')).replace(/^import .*;\r?\n/gm,'')))).join('\n');
const {CHAOXING_WRONG_PAGE_SCRIPT,CHAOXING_SESSION_PAGE_SCRIPT,HOMEWORK_PAGE_SCRIPT,ChaoxingWebSessionReader,ChaoxingWrongQuestionService,chaoxingWrongImageUrl}=await import('data:text/javascript;base64,'+Buffer.from(stripTypeScriptTypes(source,{mode:'transform'})).toString('base64'));
const fixture=await readFile(new URL('./fixtures/wrong-questions/graded-work.html',import.meta.url),'utf8');
let browser;
before(async()=>{browser=await playwright.chromium.launch({channel:process.env.STUDYHELPER_BROWSER_CHANNEL||'msedge',headless:true})});
after(async()=>{await browser?.close()});
async function page(html=fixture){const p=await browser.newPage();await p.route('**/*',route=>route.request().isNavigationRequest()?route.fulfill({contentType:'text/html; charset=utf-8',body:html}):route.abort());await p.goto('https://mooc1.chaoxing.com/mooc-ans/work/view?cpi=7&courseId=10&clazzId=20&workId=30');return p}
test('second real course without question maxima uses platform verdict and only imports question 14',async()=>{
 const html=await readFile(new URL('./fixtures/wrong-questions/fanya-real-no-question-max.html',import.meta.url),'utf8');const p=await page(html);
 try{
   let r=JSON.parse(await p.evaluate(CHAOXING_WRONG_PAGE_SCRIPT));assert.equal(r.complete,true);assert.equal(r.count,23);assert.deepEqual(r.issues,[]);assert.deepEqual(r.questions.map(q=>q.key),['814']);assert.equal(r.questions[0].initialAnswer.text,'对');assert.equal(r.questions[0].answer,'错');
   await p.locator('.marking_cuo,.marking_dui').evaluateAll(nodes=>nodes.forEach(n=>n.remove()));
   r=JSON.parse(await p.evaluate(CHAOXING_WRONG_PAGE_SCRIPT));assert.equal(r.complete,true);assert.deepEqual(r.questions.map(q=>q.key),['814']);
 }finally{await p.close()}
});
test('objective answer comparison normalizes multi-choice order and does not judge free text',async()=>{
 const p=await page('<div class="mark_title">作业<div class="resultNum">4</div></div><div class="questionLi" data-question-id="1"><h3 class="mark_name">1. (多选题) 测试题</h3><div class="mark_score">4分</div><span class="stuAnswerContent">A、C</span><span class="rightAnswerContent">CA</span></div>');
 try{let r=JSON.parse(await p.evaluate(CHAOXING_WRONG_PAGE_SCRIPT));assert.equal(r.complete,true);assert.deepEqual(r.questions,[]);
 await p.locator('.stuAnswerContent').evaluate(n=>n.textContent='B');r=JSON.parse(await p.evaluate(CHAOXING_WRONG_PAGE_SCRIPT));assert.equal(r.questions.length,1);
 await p.locator('.mark_name').evaluate(n=>n.textContent='1. (计算题) 测试题');r=JSON.parse(await p.evaluate(CHAOXING_WRONG_PAGE_SCRIPT));assert.equal(r.complete,false);assert.deepEqual(r.questions,[]);
 await p.locator('.questionLi').evaluate(n=>n.insertAdjacentHTML('beforeend','<span class="marking_cuo"></span><span class="marking_dui"></span>'));r=JSON.parse(await p.evaluate(CHAOXING_WRONG_PAGE_SCRIPT));assert.equal(r.complete,false);assert.deepEqual(r.questions,[]);
 }finally{await p.close()}
});
test('observed original-answer image host p.cldisk.com is accepted without widening to unrelated hosts',()=>{
 assert.equal(chaoxingWrongImageUrl('https://p.cldisk.com/fixture.png'),true);
 assert.equal(chaoxingWrongImageUrl('https://p.ananas.chaoxing.com/fixture.png'),true);
 for(const url of ['http://p.cldisk.com/a.png','https://p.cldisk.com.evil.test/a.png','https://evil.test/a.png'])assert.equal(chaoxingWrongImageUrl(url),false);
});
test('user-provided real Fanya template extracts two non-full-credit questions with clean answer content',async()=>{
 const html=await readFile(new URL('./fixtures/wrong-questions/fanya-real-graded-anonymized.html',import.meta.url),'utf8');const p=await page(html);
 try{const r=JSON.parse(await p.evaluate(CHAOXING_WRONG_PAGE_SCRIPT));
 assert.equal(r.complete,true);assert.deepEqual(r.issues,[]);assert.equal(r.count,8);
 assert.deepEqual(r.questions.map(q=>q.key),['701','706']);assert.deepEqual(r.questions.map(q=>q.number),[1,6]);
 const [choice,diagram]=r.questions;assert.equal(choice.answer,'C');assert.equal(choice.initialAnswer.text,'B');
 assert.match(choice.content.text,/if \(x>y\) z=0/);assert.match(choice.content.text,/A\.[\s\S]*8[\s\S]*B\.[\s\S]*9[\s\S]*C\.[\s\S]*10[\s\S]*D\.[\s\S]*7/);
 assert.equal(diagram.initialAnswer.text,'');assert.equal(diagram.content.images.length,1);assert.equal(diagram.answerImages.length,1);assert.equal(diagram.initialAnswer.images.length,2);
 }finally{await p.close()}
});
test('real Fanya extraction flows through work import and receipt prevents rereading',async()=>{
 const html=await readFile(new URL('./fixtures/wrong-questions/fanya-real-graded-anonymized.html',import.meta.url),'utf8');const p=await page(html);
 try{const detail=JSON.parse(await p.evaluate(CHAOXING_WRONG_PAGE_SCRIPT));
 const base='https://mooc1.chaoxing.com';const course={key:'10:20',title:'测试课程',url:base+'/mycourse/stu?courseid=10&clazzid=20&cpi=7'};
 let saved,receipt=false,detailCalls=0,titleCalls=0;const downloads=[];
 const site={async read(url,kind){if(kind==='space')return {kind,next:base+'/visit/interaction'};if(kind==='courses')return {kind,account:'7',items:[course]};if(kind==='course')return {kind,next:base+'/work/list'};if(kind==='works')return {kind,term:'测试课程(2026-2027-1)',total:1,next:'',items:[{key:'30',title:'已批改作业',status:'已批改',url:base+'/work/view?workId=30'}]};throw Error('unexpected page')},async readWrong(){detailCalls++;return detail},progress(){}};
 const store={async prepareAnswers(){},async readImportScope(){return {term:'2026/1',titles:['测试课程'],bindings:[]}},async saveSelectedCourses(){},async isWorkRead(){return receipt},async hasSource(){return false},async importChaoxingWork(name,courseKey,workKey,inputs){saved=inputs;receipt=true;return {imported:inputs.length,sourceKeys:inputs.map(q=>q.sourceKey)}},async queueCleanup(){},async cleanImages(){}};
 const service=new ChaoxingWrongQuestionService(store,site,async url=>{downloads.push(url);return 'file:///private/'+downloads.length+'.png'},async()=>{},async inputs=>{titleCalls++;return inputs.map(q=>({...q,title:'测试标题',titlePending:false}))});
 let result=await service.run('7',[course]);assert.equal(result.failed,0);assert.equal(result.imported,2);assert.equal(downloads.length,4);assert.equal(titleCalls,1);
 assert.deepEqual(saved.map(q=>q.sourceKey),['cx:7:10:20:30:701','cx:7:10:20:30:706']);
 assert.equal(saved[0].answer,'C');assert.equal(saved[0].initialAnswer.text,'B');assert.equal(saved[1].initialAnswer.text,'');assert.equal(saved[1].initialAnswer.images.length,2);
 result=await service.run('7',[course]);assert.equal(result.skipped,1);assert.equal(detailCalls,1);assert.equal(titleCalls,1);assert.equal(downloads.length,4);
 }finally{await p.close()}
});
test('observed Fanya structure uses questionLi leaves inside the TiMu work wrapper',async()=>{
 const html=(await readFile(new URL('./fixtures/wrong-questions/graded-complete.html',import.meta.url),'utf8'))
   .replaceAll('class="TiMu"','class="marBom60 questionLi singleQuesId"')
   .replace(/data-question-id="(\d+)"/g,(_all,id)=>'id="question'+id+'" data="'+id+'"')
   .replace('<body>','<body><div class="fanyaMarking TiMu" id="fanyaMarking">').replace('</body>','</div></body>');
 const p=await page(html);try{
   let result=JSON.parse(await p.evaluate(CHAOXING_WRONG_PAGE_SCRIPT));assert.equal(result.complete,true);assert.equal(result.count,2);assert.deepEqual(result.questions.map(q=>q.key),['101']);
   await p.locator('#question101').evaluate(n=>n.removeAttribute('data'));
   result=JSON.parse(await p.evaluate(CHAOXING_WRONG_PAGE_SCRIPT));assert.equal(result.complete,true);assert.equal(result.questions[0].key,'101');
 }finally{await p.close()}
});
test('per-question score imports zero and partial credit, skips full credit and ignores conflicting icons',async()=>{
 const html=await readFile(new URL('./fixtures/wrong-questions/graded-scores.html',import.meta.url),'utf8');const p=await page(html);
 try{const result=JSON.parse(await p.evaluate(CHAOXING_WRONG_PAGE_SCRIPT));
 assert.equal(result.complete,true);assert.deepEqual(result.issues,[]);assert.deepEqual(result.questions.map(q=>q.key),['201','202','204']);
 }finally{await p.close()}
});
test('unresolvable per-question grading is never inferred from answer text or the work total',async()=>{
 const p=await page();try{
 for(const [earned,full] of [[null,'5'],['0',null],['待批阅','5'],['-1','5'],['6','5'],['0','0']]){
   const attrs=(earned===null?'':' data-score="'+earned+'"')+(full===null?'':' data-full-score="'+full+'"');
   await p.locator('body').evaluate((n,attrs)=>{n.innerHTML='<div class="mark_title">作业<div class="resultNum">80</div></div><div class="TiMu" data-question-id="1"'+attrs+'><div class="Zy_TItle">1. 答案中提到得分：0分，满分：5分</div><div class="mark_answer">得分：0分，满分：5分</div></div>';},attrs);
   const result=JSON.parse(await p.evaluate(CHAOXING_WRONG_PAGE_SCRIPT));assert.equal(result.complete,false);assert.deepEqual(result.questions,[]);assert.match(result.issues.join(';'),/得分|满分/);
 }
 }finally{await p.close()}
});
test('real DOM extractor compares question scores and preserves options and image URLs',async()=>{
 const p=await page();try{const result=JSON.parse(await p.evaluate(CHAOXING_WRONG_PAGE_SCRIPT));
 assert.equal(result.graded,true);assert.deepEqual(result.questions.map(q=>q.key),['101','102']);assert.match(result.issues.join(';'),/得分|满分/);
 assert.equal(result.account,'7');assert.equal(result.course,'10');assert.equal(result.clazz,'20');assert.equal(result.work,'30');
 assert.equal(result.questions[0].answer,'x = 1');assert.match(result.questions[1].content.text,/选项二/);
 assert.deepEqual(result.questions[1].content.images,['https://p.ananas.chaoxing.com/fixture.png']);
 }finally{await p.close()}
});
test('ungraded page never becomes a successful wrong-question read',async()=>{
 const p=await page(fixture.replace('class="resultNum"','class="ungraded"'));try{
 const result=JSON.parse(await p.evaluate(CHAOXING_WRONG_PAGE_SCRIPT));assert.equal(result.graded,false);assert.deepEqual(result.questions,[]);
 }finally{await p.close()}
});
test('graded score beside the homework title matches the existing homework parser',async()=>{
 const html=(await readFile(new URL('./fixtures/wrong-questions/graded-complete.html',import.meta.url),'utf8'))
   .replace('<div class="mark_title">第一章作业<div class="resultNum">60</div></div>',
     '<header><div class="mark_title">第一章作业</div><div class="resultNum">60</div></header>');
 const p=await page(html);try{
   const homework=JSON.parse(await p.evaluate(HOMEWORK_PAGE_SCRIPT));assert.equal(homework.kind,'detail');assert.equal(homework.score,'60');
   const result=JSON.parse(await p.evaluate(CHAOXING_WRONG_PAGE_SCRIPT));
   assert.equal(result.graded,true);assert.equal(result.complete,true);assert.deepEqual(result.questions.map(q=>q.key),['101']);
 }finally{await p.close()}
});
test('encrypted font and missing stable question identity report issues rather than saving guessed text',async()=>{
 const p=await page();try{
 await p.locator('[data-question-id="101"] .Zy_TItle').evaluate(n=>n.classList.add('font-cxsecret'));
 await p.locator('[data-question-id="102"]').evaluate(n=>n.removeAttribute('data-question-id'));
 const result=JSON.parse(await p.evaluate(CHAOXING_WRONG_PAGE_SCRIPT));assert.equal(result.questions.length,0);
 assert.match(result.issues.join(';'),/加密字体/);assert.match(result.issues.join(';'),/题目标识/);
 }finally{await p.close()}
});

test('answer, teacher feedback and original answer image content is separated and workAnswerId is never a work ID',async()=>{
 const html=fixture.replace('</body>',`<div class="TiMu" data-question-id="105" data-score="0" data-full-score="5"><div class="Zy_TItle">5. 图片问答</div><div class="correct-answer">B<img src="/answer.png"></div><div class="teacher-comment">注意单位<img src="/comment.png"></div><div class="my-answer">A<img src="/mine.png"></div><span class="marking_cuo"></span></div></body>`);
 const p=await page(html);try{const result=JSON.parse(await p.evaluate(CHAOXING_WRONG_PAGE_SCRIPT));const q=result.questions.find(q=>q.key==='105');
 assert.match(q.answer,/教师批语：注意单位/);assert.deepEqual(q.answerImages,['https://mooc1.chaoxing.com/answer.png','https://mooc1.chaoxing.com/comment.png']);assert.equal(q.initialAnswer.text,'A');assert.deepEqual(q.initialAnswer.images,['https://mooc1.chaoxing.com/mine.png']);
 await p.goto('https://mooc1.chaoxing.com/mooc-ans/work/view?cpi=7&courseId=10&clazzId=20&workAnswerId=30');assert.equal(JSON.parse(await p.evaluate(CHAOXING_WRONG_PAGE_SCRIPT)).work,'');
 }finally{await p.close()}
});
test('missing question score prevents completing a work; all full-credit questions are a complete read',async()=>{
 const p=await page();try{const first=JSON.parse(await p.evaluate(CHAOXING_WRONG_PAGE_SCRIPT));assert.equal(first.complete,false);assert.match(first.issues.join(';'),/得分|满分/);
 await p.locator('.TiMu').evaluateAll(nodes=>nodes.forEach(n=>{n.setAttribute('data-score','10');n.setAttribute('data-full-score','10');n.querySelectorAll('.marking_cuo').forEach(m=>m.remove());n.insertAdjacentHTML('beforeend','<span class="marking_dui"></span>')}));
 const result=JSON.parse(await p.evaluate(CHAOXING_WRONG_PAGE_SCRIPT));assert.equal(result.complete,true);assert.deepEqual(result.questions,[]);
 }finally{await p.close()}
});
test('optional uid preserves existing sources but missing uid falls back to the original course parser',async()=>{
 const html=await readFile(new URL('./fixtures/wrong-questions/courses.html',import.meta.url),'utf8');const p=await page(html);
 try{const result=JSON.parse(await p.evaluate(CHAOXING_SESSION_PAGE_SCRIPT));assert.equal(result.account,'7001');assert.deepEqual(result.items.map(q=>q.key),['10:20','10:21']);assert.match(result.items[0].description,/2026 秋/);
 await p.locator('#uid').evaluate(n=>n.remove());assert.equal(JSON.parse(await p.evaluate(CHAOXING_SESSION_PAGE_SCRIPT)).account,'902');
 }finally{await p.close()}
});
test('shared homework list parser returns stable workId and pagination before detail navigation',async()=>{
 const html=await readFile(new URL('./fixtures/wrong-questions/work-list.html',import.meta.url),'utf8');const p=await page(html);
 try{const result=JSON.parse(await p.evaluate(HOMEWORK_PAGE_SCRIPT));assert.equal(result.kind,'works');assert.equal(result.total,2);assert.equal(result.items[0].key,'30');assert.match(result.next,/page=2/);assert.equal(result.items[0].status,'已批改');}finally{await p.close()}
});
test('complete sanitized graded fixture preserves inline original answer and teacher image sections',async()=>{
 const html=await readFile(new URL('./fixtures/wrong-questions/graded-complete.html',import.meta.url),'utf8');const p=await page(html);
 try{const result=JSON.parse(await p.evaluate(CHAOXING_WRONG_PAGE_SCRIPT));assert.equal(result.complete,true);assert.equal(result.count,2);assert.equal(result.total,2);const q=result.questions[0];assert.equal(q.initialAnswer.text,'A');assert.deepEqual(q.initialAnswer.images,['https://p.ananas.chaoxing.com/mine.png']);assert.deepEqual(q.answerImages,['https://p.ananas.chaoxing.com/answer.png','https://p.ananas.chaoxing.com/comment.png']);assert.equal(q.answer,'参考答案：B\n教师批语：注意单位');}finally{await p.close()}
});
test('legacy reader accepts a valid course page even when its template contains a hidden verification input',async()=>{
 const html=await readFile(new URL('./fixtures/wrong-questions/courses.html',import.meta.url),'utf8');const p=await page(html);
 try{await p.locator('body').evaluate(n=>n.insertAdjacentHTML('beforeend','<input type="hidden" name="verifyCode">'));
 const reader=new ChaoxingWebSessionReader({load(){},loading:()=>false,cancelled:()=>false,connected(){},async evaluate(script){return p.evaluate(script)}},true);
 const result=await reader.read('https://mooc1.chaoxing.com/visit/interaction','courses');assert.equal(result.kind,'courses');assert.equal(result.items.length,2);
 }finally{await p.close()}
});
