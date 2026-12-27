import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {stripTypeScriptTypes} from 'node:module';
import vm from 'node:vm';

const source=await readFile(new URL('../entry/src/main/ets/screens/ChaoxingWrongQuestionsScreen.ets',import.meta.url),'utf8');

test('leaving wrong-question collection clears the page selection even after stopping',()=>{
 const h=harness();h.screen.selected=['10:20'];h.screen.stopCollection();
 h.screen.aboutToDisappear();assert.deepEqual(Array.from(h.screen.selected),[]);
});

test('stop releases busy immediately and an old run cannot overwrite a restarted collection',async()=>{
 const h=harness();let finishOld,finishNew;const busy=[];
 h.screen.onBusy=value=>busy.push(value);h.screen.selected=['10:20'];h.screen.courses=[{key:'10:20'}];
 h.screen.reader={reset(){},cancel(){}};
 let count=0;
 h.screen.createService=()=>({cancel(){},run(){return new Promise(resolve=>{if(count++===0)finishOld=resolve;else finishNew=resolve})}});
 const old=h.screen.start();h.screen.stopCollection();assert.equal(h.screen.busy,false);
 const next=h.screen.start();assert.equal(h.screen.busy,true);
 const result={imported:0,skipped:0,failed:0,pendingTitles:0,cancelled:true,needsLogin:true,messages:['stale']};
 finishOld(result);await old;
 assert.equal(h.screen.busy,true);assert.equal(h.screen.loginVisible,false);assert.ok(!h.screen.message.includes('stale'));
 finishNew({...result,cancelled:false,needsLogin:false});await next;
 assert.equal(h.screen.busy,false);assert.equal(busy.at(-1),false);
});
function harness(){
  const end=source.indexOf('  @Builder');
  assert.ok(end>0,'native course chooser must be available');
  const body=source.slice(source.indexOf('export struct '),end)
    .replace('export struct ChaoxingWrongQuestionsScreen','class Screen').replace(/@State\s+/g,'')+'\n}\nglobalThis.Screen=Screen;';
  let next=0,reads=0;const timers=new Map(),loads=[];
  const ctx=vm.createContext({
    webview:{WebviewController:class{loadUrl(url){loads.push(url)}}},
    CHAOXING_SPACE_URL:'https://i.mooc.chaoxing.com',
    CHAOXING_LOGIN_URL:'https://passport2.chaoxing.com/',
    homeworkSiteUrl:url=>/^https:\/\/([a-z0-9-]+\.)*chaoxing\.com(?::443)?(?:\/|$)/i.test(url),
    setTimeout(fn,delay){timers.set(++next,{fn,delay});return next},clearTimeout(id){timers.delete(id)},
  });
  vm.runInContext(stripTypeScriptTypes(body,{mode:'transform'}),ctx);
  const screen=new ctx.Screen();screen.loadCourses=()=>{reads++};
  return {screen,timers,loads,get reads(){return reads},expire(){const [id,timer]=timers.entries().next().value;timers.delete(id);timer.fn()}};
}
test('wrong import follows repaired homework startup: Web.src owns initial navigation',()=>{
  assert.match(source,/Web\(\{\s*src:\s*CHAOXING_SPACE_URL,/);
  const attached=source.slice(source.indexOf('.onControllerAttached('),source.indexOf('.onPageBegin('));
  assert.doesNotMatch(attached,/this\.web\.loadUrl\(/);
  assert.match(attached,/waitForInitialLoad\(\)/);
});
test('wrong course discovery starts once after a trusted nonblank page and cancels the timer',()=>{
  const h=harness();h.screen.waitForInitialLoad();
  h.screen.startCoursesAfterLoad('about:blank');assert.equal(h.reads,0);
  h.screen.startCoursesAfterLoad('https://i.mooc.chaoxing.com');
  h.screen.startCoursesAfterLoad('https://i.mooc.chaoxing.com/space/index');
  assert.equal(h.reads,1);assert.equal(h.timers.size,0);
});
test('wrong import timeout does not remain loading and retry can resume course discovery',()=>{
  const h=harness();h.screen.waitForInitialLoad();assert.equal([...h.timers.values()][0].delay,30000);
  h.expire();assert.equal(h.screen.loading,false);assert.equal(h.screen.initialLoadFailed,true);
  assert.match(h.screen.message,/超时/);
  h.screen.startCoursesAfterLoad('https://i.mooc.chaoxing.com');assert.equal(h.reads,0);
  h.screen.retryInitialLoad();assert.deepEqual(h.loads,['https://i.mooc.chaoxing.com']);
  h.screen.startCoursesAfterLoad('https://i.mooc.chaoxing.com');assert.equal(h.reads,1);
});
test('wrong import rejects unsupported redirect and stops startup after leaving',()=>{
  const h=harness();h.screen.waitForInitialLoad();h.screen.startCoursesAfterLoad('https://example.com');
  assert.equal(h.screen.initialLoadFailed,true);assert.equal(h.reads,0);
  h.screen.retryInitialLoad();h.screen.aboutToDisappear();assert.equal(h.timers.size,0);
  h.screen.startCoursesAfterLoad('https://i.mooc.chaoxing.com');h.screen.retryInitialLoad();
  assert.equal(h.reads,0);assert.equal(h.loads.length,1);
});
test('a normal timeout does not send the course chooser back to login',async()=>{
  const h=harness();h.screen.selected=['10:20'];
  h.screen.createService=()=>({async run(){return {imported:0,skipped:0,failed:1,pendingTitles:0,cancelled:false,needsLogin:false,messages:['数学：页面未完整加载，请检查网络或登录状态']};}});
  await h.screen.start();assert.equal(h.screen.loginVisible,false);assert.deepEqual(h.loads,[]);
  assert.match(h.screen.message,/页面未完整加载/);
});
test('a typed authentication failure still displays the login page',async()=>{
  const h=harness();h.screen.selected=['10:20'];
  h.screen.createService=()=>({async run(){return {imported:0,skipped:0,failed:1,pendingTitles:0,cancelled:false,needsLogin:true,messages:['会话已失效']};}});
  await h.screen.start();assert.equal(h.screen.loginVisible,true);assert.deepEqual(h.loads,['https://passport2.chaoxing.com/']);
});
