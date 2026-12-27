// Actual Chromium DOM + production observer/validator/repository. Model reasoning is NOT tested here.
import assert from 'node:assert/strict';
import test, { before, after } from 'node:test';
import { createServer } from 'node:http';
import { readFile } from 'node:fs/promises';
import { createRequire } from 'node:module';
import { join } from 'node:path';
import { api } from './course-agent-test-api.mjs';

const require = createRequire(import.meta.url);
let playwright;
try { playwright = require('playwright'); } catch {
  playwright = require(join(process.env.STUDYHELPER_TEST_NODE_MODULES ||
    join(process.env.USERPROFILE, '.cache/codex-runtimes/codex-primary-runtime/dependencies/node/node_modules'), 'playwright'));
}
const root = new URL('./fixtures/course-import/', import.meta.url);
const expected = JSON.parse(await readFile(new URL('generic-expected.json', root), 'utf8'));
const observer = new URL('../entry/src/main/resources/rawfile/course-import/observe.js', import.meta.url);

test('plain timetable without teaching weeks is observed and becomes a pending native preview', async () => {
  const {page,snapshot}=await observe('generic-no-weeks.html');
  try {
    assert.equal(snapshot.coverage,'complete');
    assert.deepEqual(snapshot.issues,[]);
    const blocks=snapshot.regions.flatMap(r=>r.blocks), courses=blocks.filter(b=>b.kind==='course');
    assert.equal(courses.length,3);
    const names=['线性代数','算法设计','大学英语'];
    const entries=names.map(title=>{
      const course=courses.find(b=>b.text.includes(title));
      const day=blocks.find(b=>b.kind==='header'&&b.column===course.column&&/^星期/.test(b.text));
      const section=blocks.find(b=>b.kind==='header'&&b.row===course.row&&/节$/.test(b.text));
      return {title,teacher:'',location:'',weekday:day.text==='星期一'?'1':'2',sections:section.text.replace(/第|节/g,''),weeks:'',
        titleEvidence:[course.id],weekdayEvidence:[day.id],sectionsEvidence:[section.id],weeksEvidence:[]};
    });
    const candidate={academicTerm:'',coverage:'complete',accountedBlockIds:courses.map(b=>b.id),entries};
    const result=api.validateCourseCandidate(JSON.stringify(candidate),snapshot,blocks.map(b=>b.id));
    assert.equal(result.ok,true,result.errors.join(';'));
    assert.ok(result.draft.entries.every(e=>e.weeks.length===0));
    const resolved=api.resolveMissingCourseWeeks(result.draft,2,18);
    assert.ok(resolved.entries.every(e=>e.weeks.length===17&&e.weeks[0]===2&&e.weeks.at(-1)===18));
  } finally {await page.close();}
});

test('weekless single-week title is still rejected as an incomplete semester', async () => {
  const {page}=await observe('generic-no-weeks.html');
  try {
    await page.locator('h1').evaluate(node=>{node.textContent='第3周课表';});
    const snapshot=JSON.parse(await page.evaluate(()=>window.__studyHelperCaptureCoursePage('single-week')));
    assert.equal(snapshot.coverage,'partial');
    assert.match(snapshot.issues.join(';'),/单周/);
  } finally {await page.close();}
});
let server, browser, base;
before(async () => {
  server = createServer(async (req, res) => {
    const file = new URL(req.url,'http://localhost').pathname.slice(1);
    if (!/^[a-z-]+\.html$/.test(file)) {res.writeHead(404);return res.end();}
    try {res.setHeader('Content-Type','text/html;charset=utf-8');res.end(await readFile(new URL(file,root)));}
    catch {res.writeHead(404);res.end();}
  });
  await new Promise(resolve => server.listen(0,'127.0.0.1',resolve));
  base = 'http://127.0.0.1:' + server.address().port;
  browser = await playwright.chromium.launch({channel:process.env.STUDYHELPER_BROWSER_CHANNEL || 'msedge',headless:true});
});
after(async () => {await browser?.close();if(server)await new Promise(resolve=>server.close(resolve));});
async function observe(file) {
  const page = await browser.newPage({viewport:{width:440,height:900}});
  await page.goto(base+'/'+file);
  await page.addScriptTag({path:observer.pathname.replace(/^\/(\w:)/,'$1')});
  const raw = await page.evaluate(() => window.__studyHelperCaptureCoursePage('read-browser'));
  const snapshot = api.parseCoursePageSnapshot(raw,'read-browser',base);
  return {page,raw,snapshot};
}
const clean = text=>text.replace(/\s/g,'').replace(/（/g,'(').replace(/）/g,')').replace(/[—–~～至]/g,'-');

for (const [file, records] of Object.entries(expected)) test('generic DOM fixture: '+file, async () => {
  const {page,snapshot}=await observe(file);
  try {
    assert.equal(await page.evaluate(()=>window.__studyHelperDetectCourseSystem()),'');
    assert.equal(snapshot.coverage,'complete',JSON.stringify(snapshot.issues));
    const blocks=snapshot.regions.flatMap(r=>r.blocks), courses=blocks.filter(b=>b.kind==='course');
    assert.ok(courses.length>0);
    const entries=records.map(record=>{
      const title=courses.find(b=>b.text.includes(record.title)); assert.ok(title,record.title+' missing');
      const region=snapshot.regions.find(r=>r.blocks.includes(title));
      const row=region.blocks.filter(b=>b.row===title.row);
      const day='星期'+['一','二','三','四','五','六','日'][Number(record.weekday)-1];
      const days=blocks.filter(b=>b.text.includes(day) && (b.id===title.id ||
        (b.row===title.row&&region.blocks.includes(b)) || (b.kind==='header'&&b.column===title.column&&b.row<=title.row)));
      const sections=blocks.filter(b=>/\d.*节/.test(b.text) && (b.id===title.id ||
        (region.blocks.includes(b)&&b.row>=title.row&&b.row<title.row+title.rowSpan) ||
        (region.blocks.includes(b)&&b.kind==='header'&&b.column===title.column&&b.row<=title.row)));
      const weeks=blocks.filter(b=>clean(b.text).includes(clean(record.weeks)) &&
        (b.kind==='context'||b.id===title.id||(region.blocks.includes(b)&&b.row===title.row)));
      return {...record,titleEvidence:(region.kind==='table'?row:[title]).map(b=>b.id),weekdayEvidence:days.map(b=>b.id),
        sectionsEvidence:sections.map(b=>b.id),weeksEvidence:weeks.map(b=>b.id)};
    });
    const candidate={academicTerm:'2026 秋季',coverage:'complete',entries,accountedBlockIds:courses.map(b=>b.id)};
    const validated=api.validateCourseCandidate(JSON.stringify(candidate),snapshot,blocks.map(b=>b.id));
    assert.equal(validated.ok,true,validated.errors.join(';'));
    const expanded=records.reduce((n,r)=>n+api.parseCourseSections(r.sections).length,0);
    assert.equal(validated.draft.entries.length,expanded);
    for(const record of records){
      const actual=validated.draft.entries.filter(e=>e.title===record.title);
      assert.equal(actual.length,api.parseCourseSections(record.sections).length);
      for(const item of actual){assert.equal(item.weekday,Number(record.weekday));assert.equal(item.teacher,record.teacher);
        assert.equal(item.location,record.location);assert.deepEqual(item.weeks,api.parseCourseWeeks(record.weeks));}
    }
  } finally {await page.close();}
});
test('single week and pagination are explicitly incomplete',async()=>{
  const {page,snapshot}=await observe('generic-partial.html');
  assert.equal(snapshot.coverage,'partial');assert.ok(snapshot.issues.length>0);await page.close();
});
test('hidden credentials, scripts and personal nav text do not enter snapshot',async()=>{
  const {page,raw}=await observe('generic-injection.html');
  assert.doesNotMatch(raw,/FAKE_SECRET|FAKE_HIDDEN|FAKE_SCRIPT|FAKE_STUDENT/);
  assert.match(raw,/计算机网络/);await page.close();
});
test('missing weeks cannot be invented to create a valid candidate',async()=>{
  const {page,snapshot}=await observe('generic-missing.html');
  const blocks=snapshot.regions.flatMap(r=>r.blocks),course=blocks.find(b=>b.kind==='course');
  const candidate={academicTerm:'',coverage:'complete',accountedBlockIds:[course.id],entries:[{title:'计算机网络',teacher:'黄彬彬',location:'下沙 第3教研楼415',
    weekday:'3',sections:'6-7',weeks:'1-5周,8-17周',titleEvidence:[course.id],weekdayEvidence:[course.id],
    sectionsEvidence:[course.id],weeksEvidence:[course.id]}]};
  assert.equal(api.validateCourseCandidate(JSON.stringify(candidate),snapshot,blocks.map(b=>b.id)).ok,false);
  await page.close();
});

test('whole-page discovery includes off-screen timetable and excludes unrelated grades/pagination',async()=>{
  const {page,raw,snapshot}=await observe('generic-portal-table.html');
  assert.equal(await page.evaluate(()=>scrollY),0);
  assert.equal(await page.locator('#schedule table').evaluate(n=>n.getBoundingClientRect().top>innerHeight),true);
  assert.equal(snapshot.coverage,'complete');
  assert.equal(snapshot.regions.filter(r=>r.kind==='table').length,1);
  assert.match(raw,/计算机网络/);
  assert.doesNotMatch(raw,/成绩表干扰课程|1-20周|当周消息|FAKE_|门户版权/);
  assert.equal(await page.evaluate(()=>typeof window.__studyHelperSelectCourseRegion),'undefined');
  assert.equal(await page.evaluate(()=>typeof window.__studyHelperCancelCourseSelection),'undefined');
  await page.close();
});

test('all timetable tables are retained and layout tables do not duplicate records',async()=>{
  const detail=await observe('generic-detail-table.html');
  assert.equal(detail.snapshot.regions.filter(r=>r.kind==='table').length,2);
  await detail.page.close();
  const nested=await observe('generic-nested-table.html');
  assert.equal(nested.snapshot.regions.filter(r=>r.kind==='table').length,1);
  assert.equal(nested.snapshot.regions.flatMap(r=>r.blocks).filter(b=>b.text.includes('计算机网络')).length,1);
  await nested.page.close();
});

test('non-timetable tables and visible login forms cannot become course snapshots',async()=>{
  const {page}=await observe('generic-portal-table.html');
  await page.locator('#schedule').evaluate(n=>n.remove());
  let raw=await page.evaluate(()=>window.__studyHelperCaptureCoursePage('no-course'));
  assert.match(raw,/未找到可读课程结构/);
  assert.doesNotMatch(raw,/成绩表干扰课程/);
  await page.setContent('<input type="password" value="FAKE_PASSWORD"><table><tr><td>课程：不得读取 星期三 第1-2节 1-16周</td></tr></table>');
  raw=await page.evaluate(()=>window.__studyHelperCaptureCoursePage('login'));
  assert.match(raw,/登录或验证表单/);
  assert.doesNotMatch(raw,/FAKE_PASSWORD|不得读取/);
  await page.close();
});

test('whole-page scan traverses same-origin frames and open shadow components',async()=>{
  const {page}=await observe('generic-table.html');
  const html=await page.locator('body').innerHTML();
  await page.setContent('<iframe style="width:100%;height:700px"></iframe>');
  await page.locator('iframe').evaluate((n,html)=>{n.contentDocument.body.innerHTML=html;},html);
  let snapshot=await page.evaluate(()=>JSON.parse(window.__studyHelperCaptureCoursePage('frame')));
  assert.equal(snapshot.coverage,'complete',snapshot.issues.join(';'));
  assert.equal(snapshot.regions.filter(r=>r.kind==='table').length,1);
  assert.ok(snapshot.regions.flatMap(r=>r.blocks).some(b=>b.text.includes('计算机网络')));
  await page.setContent('<div id="component"></div>');
  await page.locator('#component').evaluate((n,html)=>{n.attachShadow({mode:'open'}).innerHTML=html;},html);
  snapshot=await page.evaluate(()=>JSON.parse(window.__studyHelperCaptureCoursePage('shadow')));
  assert.equal(snapshot.coverage,'complete',snapshot.issues.join(';'));
  assert.equal(snapshot.regions.filter(r=>r.kind==='table').length,1);
  await page.close();
});

test('rich course details retain supplied metadata and never expand academic-hour numbers into time or weeks',async()=>{
  const {page,raw,snapshot}=await observe('generic-table.html');
  for(const text of ['【调】计算机网络','第6-7节','1-5周,8-17周','黄彬彬','下沙 第3教研楼415',
    '(2026-2027-1)-A0512040-01','24052311;24052312','考试','理论学时','课外上机学时','实验学时','总学时','学分'])assert.ok(raw.includes(text),text);
  assert.match(raw,/1-17周\(单\)/);assert.match(raw,/2-16周\(双\)/);assert.match(raw,/1-5周,7-10周/);
  assert.equal(snapshot.regions.flatMap(r=>r.blocks).filter(b=>b.kind==='course').length,4);
  await page.close();
});

for(const [file,system,count] of [['zhengfang.html','zhengfang_new',3],['qiangzhi.html','qiangzhi',2]])
test('regenerated rich legacy fixture still uses the existing local parser: '+system,async()=>{
  const page=await browser.newPage();await page.goto(base+'/'+file);
  await page.addScriptTag({path:new URL('../entry/src/main/resources/rawfile/course-import/extract.js',import.meta.url).pathname.replace(/^\/(\w:)/,'$1')});
  await page.evaluate(system=>window.__studyHelperStartImport('rich-legacy',system),system);
  const raw=await page.evaluate(()=>window.__studyHelperCourseImport.result);
  const draft=api.parseCourseImport(raw,'rich-legacy',system,base);
  assert.deepEqual(draft.errors,[]);assert.equal(draft.entries.length,count);
  assert.equal(draft.entries.find(e=>e.title==='计算机网络').startSection,6);
  assert.equal(draft.entries.find(e=>e.title==='计算机网络').teacher,'黄彬彬');
  await page.close();
});
