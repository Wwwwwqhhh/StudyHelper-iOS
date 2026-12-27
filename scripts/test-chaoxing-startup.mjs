import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {stripTypeScriptTypes} from 'node:module';
import vm from 'node:vm';

const source=await readFile(new URL('../entry/src/main/ets/screens/ChaoxingConnectionScreen.ets',import.meta.url),'utf8');

const body=source.slice(source.indexOf('export struct '),source.indexOf('  @Builder'))
  .replace('export struct ChaoxingConnectionScreen','class ChaoxingConnectionScreen')
  .replace(/@State\s+/g,'')+'\n}\nglobalThis.Screen=ChaoxingConnectionScreen;';
function harness(syncRequested=true){
  let next=0;
  const timers=new Map();
  const loads=[];
  const context=vm.createContext({
    CHAOXING_HOME:'https://i.mooc.chaoxing.com',CHAOXING_LOGIN:'https://passport2.chaoxing.com/',CHAOXING_LOGOUT:'https://passport2.chaoxing.com/logout',
    webview:{WebviewController:class {loadUrl(url){loads.push(url)}}},TextInputController:class {},
    setTimeout(fn,delay){timers.set(++next,{fn,delay});return next},clearTimeout(id){timers.delete(id)},
  });
  vm.runInContext(stripTypeScriptTypes(body,{mode:'transform'}),context);
  const screen=new context.Screen();screen.syncRequested=syncRequested;
  let syncs=0;screen.sync=()=>{syncs++};
  return {screen,timers,loads,get syncs(){return syncs},expire(){const [id,timer]=timers.entries().next().value;timers.delete(id);timer.fn()}};
}

test('initial Web navigation has one source and controller attachment does not override it',()=>{
  assert.match(source,/Web\(\{ src: this\.syncRequested \? CHAOXING_HOME : CHAOXING_LOGIN, controller: this\.controller \}\)/);
  const attached=source.slice(source.indexOf('.onControllerAttached('),source.indexOf('.javaScriptAccess('));
  assert.doesNotMatch(attached,/loadUrl\(/);
  assert.match(attached,/waitForInitialLoad\(\)/);
  assert.match(source,/this\.startSyncAfterLoad\(event\.url\)/);
});
test('successful initial page starts synchronization once and removes the startup timer',()=>{
  const h=harness();h.screen.waitForInitialLoad();assert.equal(h.timers.size,1);
  h.screen.startSyncAfterLoad('https://i.mooc.chaoxing.com/space/index');
  h.screen.startSyncAfterLoad('https://i.mooc.chaoxing.com/space/index');
  assert.equal(h.syncs,1);assert.equal(h.timers.size,0);
});
test('blank completion never starts sync and timeout offers retry rather than infinite loading',()=>{
  const h=harness();h.screen.waitForInitialLoad();h.screen.startSyncAfterLoad('about:blank');
  assert.equal(h.syncs,0);assert.equal([...h.timers.values()][0].delay,30000);
  h.expire();assert.equal(h.screen.loading,false);assert.equal(h.screen.initialLoadFailed,true);
  assert.match(h.screen.message,/超时/);assert.match(source,/Button\('重试加载学习通'\)/);
  h.screen.startSyncAfterLoad('https://i.mooc.chaoxing.com');assert.equal(h.syncs,0);
});
test('retry resets failure, opens only the trusted home and can start successfully',()=>{
  const h=harness();h.screen.waitForInitialLoad();h.expire();h.screen.retryInitialLoad();
  assert.equal(h.screen.initialLoadFailed,false);assert.equal(h.screen.loading,true);
  assert.deepEqual(h.loads,['https://i.mooc.chaoxing.com']);assert.equal(h.timers.size,1);
  h.screen.startSyncAfterLoad('https://passport2.chaoxing.com/login');assert.equal(h.syncs,1);
  assert.equal(h.timers.size,0);
});
test('initial load errors and rejected redirects preserve an actionable inline failure',()=>{
  const h=harness();h.screen.waitForInitialLoad();h.screen.failInitialLoad('页面加载失败');
  assert.equal(h.timers.size,0);assert.equal(h.screen.initialLoadFailed,true);assert.equal(h.syncs,0);
  h.screen.retryInitialLoad();h.screen.startSyncAfterLoad('https://example.com/');
  assert.equal(h.screen.initialLoadFailed,true);assert.match(h.screen.message,/不支持/);assert.equal(h.syncs,0);
  h.screen.controller.loadUrl=()=>{throw Error('not attached')};h.screen.retryInitialLoad();
  assert.match(h.screen.message,/未能打开/);assert.equal(h.timers.size,0);
});
test('leaving the component cancels pending startup and ignores late page completion',()=>{
  const h=harness();h.screen.waitForInitialLoad();h.screen.aboutToDisappear();
  assert.equal(h.timers.size,0);h.screen.startSyncAfterLoad('https://i.mooc.chaoxing.com');
  assert.equal(h.syncs,0);h.screen.retryInitialLoad();assert.equal(h.loads.length,0);
});
test('ordinary connection page does not create a synchronization startup timer',()=>{
  const h=harness(false);h.screen.waitForInitialLoad();
  h.screen.startSyncAfterLoad('https://i.mooc.chaoxing.com');
  assert.equal(h.timers.size,0);assert.equal(h.syncs,0);
});
