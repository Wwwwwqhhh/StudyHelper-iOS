import assert from 'node:assert/strict';
import test from 'node:test';
import { readFile } from 'node:fs/promises';
import { stripTypeScriptTypes } from 'node:module';

const source = path => readFile(new URL('../' + path, import.meta.url), 'utf8');
const page = await source('entry/src/main/ets/pages/Index.ets');
const events = await source('entry/src/main/ets/services/IOSPageEvents.js');
const bind = (subscribe, sample) => new Function('onIOSEvent', 'iosCall',
  events.replace(/^import .*;\r?\n/, '').replace('export function', 'function') +
  '\nreturn bindIOSPageEvents;')(subscribe, sample);
const settled = () => new Promise(resolve => setImmediate(resolve));

test('iOS top inset follows the safe area, ignores stale samples and stops after disposal', async () => {
  for (const rotate of [true, false]) {
    const hooks = {}, seen = [];
    let resolve;
    const sample = new Promise(done => { resolve = done; });
    const dispose = bind(async (topic, callback) => {
      hooks[topic] = callback;
      return () => {};
    }, () => sample)(() => {}, () => {}, undefined, top => seen.push(top));
    await settled();
    if (rotate) hooks.pageTopInset('44');
    resolve('59');
    await settled();
    hooks.pageTopInset('-4');
    hooks.pageTopInset('0');
    dispose();
    hooks.pageTopInset('60');
    assert.deepEqual(seen, [rotate ? 44 : 59, 0]);
  }
});

test('page keyboard and back events remove both listeners on teardown, including late registration', async () => {
  let release;
  const pending = new Promise(resolve => { release = resolve; });
  const removed = [], calls = [], hooks = {};
  const dispose = bind(async (topic, callback) => {
    hooks[topic] = callback;
    if (topic === 'pageBack') await pending;
    return () => removed.push(topic);
  })(() => calls.push('back'), value => calls.push(value));
  await settled();
  hooks.pageKeyboard('shown');
  hooks.pageKeyboard('hidden');
  assert.deepEqual(calls, [true, false]);
  dispose();
  assert.deepEqual(removed, ['pageKeyboard']);
  hooks.pageBack();
  hooks.pageKeyboard('shown');
  assert.deepEqual(calls, [true, false]);
  release();
  await settled();
  dispose();
  assert.deepEqual(removed, ['pageKeyboard', 'pageBack']);
});

function pageHarness(platform, cancelSpeech = () => false) {
  const methods = page.slice(page.indexOf('  private setupIOSPage()'), page.indexOf('  switchTab(tab:'));
  const code = stripTypeScriptTypes('class Page {\n' + methods.replace("import('../services/IOSPageEvents')", 'load()') +
    '\n}', {mode:'transform'});
  const calls = [];
  const adapter = {bindIOSPageEvents(back, keyboard) {
    adapter.back = back;
    adapter.keyboard = keyboard;
    return () => calls.push('dispose');
  }};
  const Page = new Function('currentPlatform','cancelActiveSpeech','load','KeyboardAvoidMode',
    code + ';return Page;')(() => platform, cancelSpeech, async () => adapter, { RESIZE:'resize' });
  const instance = Object.assign(new Page(), {
    alive: true, iosPageGeneration: 0, sheet:'', completionStage:'', deletionKind:'', selectedTab:1,
    getUIContext: () => ({setKeyboardAvoidMode: mode => calls.push(mode)}),
    showNotice: message => calls.push(message),
    rootBack: {reset() {}, press: () => {calls.push('double'); return 'prompt';}}
  });
  return {instance, calls, adapter};
}

test('iOS edge swipe reaches all four root folder dialogs without leaving the current tab', async () => {
  const screen = await source('entry/src/main/ets/screens/WrongQuestionsScreen.ets');
  const extract = (from, to) => screen.slice(screen.indexOf(from), screen.indexOf(to,screen.indexOf(from)));
  const Child = new Function(stripTypeScriptTypes('class Child {' +
    extract('  private goBack()', '  private change()') +
    extract('  private closeDialog()', '  private showImage(') + '}', {mode:'transform'}) + ';return Child')();
  const {instance, adapter, calls} = pageHarness('ios');
  instance.setupIOSPage();
  await settled();
  const child = new Child();
  Object.assign(instance, {selectedTab:4, wrongQuestionSubpage:false, wrongQuestionBack:()=>child.goBack()});
  for (const dialog of ['new','rename','clear','delete']) {
    child.dialog = dialog;
    adapter.back();
    assert.equal(child.dialog, '', dialog);
    assert.equal(instance.selectedTab, 4);
  }
  assert.deepEqual(calls, ['resize']);
});

test('iOS edge swipe cancels recording on the chat tab without an exit prompt', async () => {
  let cancelled = 0;
  const {instance, adapter, calls} = pageHarness('ios', () => {cancelled++; return true;});
  instance.selectedTab = 3;
  instance.setupIOSPage();
  await settled();
  adapter.back();
  assert.equal(cancelled, 1);
  assert.deepEqual(calls, ['resize']);
});

test('iOS picker reports actionable errors through the actual shared chat filter', async () => {
  const js = await source('entry/src/main/ets/services/IOSChatAttachment.js');
  const composer = await source('entry/src/main/ets/components/ChatComposer.ets');
  const start = composer.indexOf('this.attachmentError = /^');
  assert.ok(start >= 0);
  const filter = new Function('message','return ' + composer.slice(start + 'this.attachmentError = '.length,
    composer.indexOf(';', start)));
  const create = new Function('iosCall',js.replace(/^import .*;\r?\n/,'').replace('export ', '')+';return pickFile;');
  for (const [message, expected] of [
    ['文件超过大小限制，请拆分或压缩后重试', /超过/],
    ['附件超过 8 KB，请截取所需片段后重试', /8 KB/],
    ['附件超过 8 MiB，请压缩后重试', /8 MiB/],
    ['附件原图超过 32 MiB，请压缩后重试', /32 MiB/],
    ['文字编码异常，请转换为 UTF-8 后重试', /UTF-8/],
    ['无法转换照片，请选择 JPEG 或 PNG 图片', /JPEG/],
    ['不支持此附件格式', /格式/],
    ['iOS 操作超时，请重试', /超时/],
    ['private /tmp/error', /^无法读取附件，请重新选择文件$/],
    ['无法读取 /private/secret', /^无法读取附件，请重新选择文件$/]
  ]) {
    const pick = create(async () => { throw Error(message); });
    await assert.rejects(pick(), error => {assert.match(filter(error.message),expected);return true;});
  }
  assert.equal(await create(async()=>null)(), null);
});

test('iOS edge swipe closes child pages, leaves main tabs alone and never invokes double-back exit', async () => {
  const {instance, calls, adapter} = pageHarness('ios');
  instance.setupIOSPage();
  await settled();
  adapter.keyboard(true);
  assert.equal(instance.iosKeyboardShown, true);
  adapter.keyboard(false);
  assert.equal(instance.iosKeyboardShown, false);
  adapter.back();
  assert.deepEqual(calls, ['resize']);
  instance.sheet = 'ai-tools';
  adapter.back();
  assert.equal(instance.sheet, 'settings');
  instance.sheet = '';
  instance.onBackPress();
  assert.equal(calls.length, 2);
  assert.match(calls[1], /主屏幕/);
});

test('late iOS page load does not bind after leaving and non-iOS back policy is unchanged', async () => {
  const {instance, adapter} = pageHarness('ios');
  instance.setupIOSPage();
  instance.alive = false;
  await settled();
  assert.equal(adapter.back, undefined);
  for (const platform of ['android','harmony']) {
    const other = pageHarness(platform);
    other.instance.onBackPress();
    assert.deepEqual(other.calls, ['double','再次点击以退出应用']);
  }
  assert.match(page, /if \(currentPlatform\(\) === 'ios'\) this.setupIOSPage\(\)/);
});

test('native keyboard, edge swipe, local networking and HEIC conversion are confined to iOS', async () => {
  const controller = await source('.arkui-x/ios/app/EntryEntryAbilityViewController.m');
  assert.match(controller, /UIRectEdgeLeft/);
  assert.match(controller, /CGRectIntersection/);
  assert.match(controller, /emit:@"pageKeyboard"/);
  assert.match(controller, /emit:@"pageBack"/);
  for (const notification of ['UIKeyboardWillChangeFrameNotification', 'UIKeyboardWillHideNotification']) {
    assert.match(controller, new RegExp('removeObserver:self name:' + notification));
  }
  const info = await source('.arkui-x/ios/app/Info.plist');
  assert.match(info, /NSAllowsLocalNetworking<\/key>\s*<true\/>/);
  assert.doesNotMatch(info, /NSAllowsArbitraryLoads/);
  const bridge = await source('.arkui-x/ios/app/StudyHelperIOSBridge.mm');
  assert.match(bridge, /!knowledge && .*@"heic".*@"heif"/);
  assert.match(bridge, /questionImageData:original request:request/);
  assert.match(bridge, /stringByAppendingPathExtension:suffix/);
});

test('widget preserves separate defaults, refresh does not toggle and midnight entries retain selected week', async () => {
  const widget = await source('.arkui-x/ios/ScheduleWidget/StudyHelperScheduleWidget.swift');
  assert.match(widget, /@available\(iOSApplicationExtension 17.0, \*\)\s*struct UpdateScheduleIntent: AppIntent/);
  assert.match(widget, /startsNext \? "StudyHelperNextWeekSchedule" : "StudyHelperSchedule"/);
  assert.match(widget, /if toggle \{\s*defaults.set\(!WeekSelection.read\(startsNext, slot\), forKey: key\)/);
  assert.match(widget, /defaults.removeObject\(forKey: key \+ "\.page"\)/);
  assert.match(widget, /WidgetCenter.shared.reloadTimelines\(ofKind: kind\)/);
  assert.match(widget, /nextWeek: current.nextWeek, startsNext: startsNext/);
  for (const toggle of [true,false]) assert.ok(widget.includes(
    `Button(intent: UpdateScheduleIntent(startsNext: entry.startsNext, toggle: ${toggle}, slot: entry.slot)`));
  assert.match(widget, /AppIntentConfiguration\(kind: "StudyHelperCustomSchedule"/);
  assert.match(widget, /slot: max\(1, options.number\)/);
  assert.match(widget, /entry.endTime\(section\)/);
  assert.match(widget, /!entry.nextWeek && day == entry.day \? Color\(courseHex: "#EAF0DF"\)/);
  assert.match(widget, /entry.page \+ 1\) % entry.pageCount/);
  assert.match(widget, /\.last >= entry.firstRow && \$0.first <= entry.lastRow/);
  assert.match(widget, /week < first \|\| week > last/);
  assert.match(widget, /rotationEffect/);
});

test('iOS permissions offer an explicit Settings action and avoid late permission prompts', async () => {
  const bridge = await source('.arkui-x/ios/app/StudyHelperIOSBridge.mm');
  const settings = bridge.slice(bridge.indexOf('- (void)offerPermissionSettings:'), bridge.indexOf('- (void)dispatchOperation:'));
  assert.match(settings, /UIApplicationStateActive/);
  assert.match(settings, /UIAlertActionStyleCancel/);
  assert.match(settings, /actionWithTitle:@"打开设置"[\s\S]+handler:\^[\s\S]+UIApplicationOpenSettingsURLString/);
  assert.match(bridge, /offerPermissionSettings:@"相机"/);
  assert.match(bridge, /offerPermissionSettings:@"麦克风"/);
  assert.match(bridge, /if \(!self.requests\[requestID\] \|\| self.disposed\) return;/);
  assert.equal((bridge.match(/SHSizeError\(request, maximum\)/g) || []).length, 2);
});

test('oversized widget snapshots keep the current and upcoming weeks only, with explicit bounds', async () => {
  const js = await source('entry/src/main/ets/services/IOSScheduleWidget.js');
  const create = new Function('iosCall', js.replace(/^import .*;\r?\n/gm,'').replace(/^export /gm,'') +
    ';return publishIOSScheduleWidget;');
  const calls = [];
  const publish = create(async (op, args) => {
    assert.equal(op, 'publishWidget');
    calls.push(JSON.parse(args.json));
    if (calls.length === 1) throw Error('scheduleWidgetTooLarge');
  });
  const data = {version:1, term:'秋季', weeks:[1,2,3,4,5].map(week=>({week}))};
  await publish(JSON.stringify(data),2);
  assert.deepEqual(calls,[data,{...data,firstWeek:2,lastWeek:4,weeks:data.weeks.slice(1,4)}]);
  let attempts = 0;
  const failed = create(async () => {attempts++;throw Error('container unavailable');});
  await assert.rejects(failed(JSON.stringify(data),2),/container unavailable/);
  assert.equal(attempts,1);
});

test('foreground refresh reads saved data, handles a cleared schedule and ignores superseded reads', async () => {
  const methods = page.slice(page.indexOf('  private iosWidgetFailure('),page.indexOf('  private openWidgetSchedule('));
  const output = [], notices = [];
  const Page = new Function('emptyScheduleWidgetSnapshot','makeScheduleWidgetSnapshot','getAIStorageContext',
    'publishScheduleWidget', stripTypeScriptTypes('class Page {'+methods+'}',{mode:'transform'})+';return Page;')(
      ()=>({empty:true}), (date,term,entries,times)=>({date,term,entries,times}), x=>x, (_,v)=>output.push(v));
  const p = Object.assign(new Page(),{alive:true,storageReady:true,iosScheduleRevision:0,
    getUIContext:()=>({getHostContext:()=>({})}),showNotice:m=>notices.push(m)});
  let resolve;
  const pending = new Promise(done=>{resolve=done;});
  const schedule = {startDate:'2026-09-07',academicTerm:'秋',entries:[1]};
  p.repository = {readSchedule:()=>pending, readCourseTimetable:async()=>[2]};
  const old = p.refreshIOSSchedule();
  p.repository.readSchedule = async()=>undefined;
  await p.refreshIOSSchedule();
  resolve(schedule);
  await old;
  assert.deepEqual(output,[{empty:true}]);
  p.repository.readSchedule = async()=>schedule;
  await p.refreshIOSSchedule();
  assert.deepEqual(output[1],{date:schedule.startDate,term:'秋',entries:[1],times:[2]});
  p.repository.readSchedule = async()=>{throw Error('db');};
  await p.refreshIOSSchedule();
  assert.equal(output.length,2);
  assert.match(notices[0], /同步失败/);
});
