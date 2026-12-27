import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const root=new URL('../',import.meta.url);
const read=path=>readFile(new URL(path,root),'utf8');
const turn=()=>new Promise(resolve=>setImmediate(resolve));
function deferred(){let resolve;const promise=new Promise(yes=>{resolve=yes;});return {promise,resolve};}
async function harness(options={}) {
  const text=(await read('entry/src/main/ets/services/IOSScheduleWidget.js'))
    .replace(/^import .*;\r?\n/gm,'').replace(/^export /gm,'');
  const events=new Map(),calls=[];let pending=options.pending??'',subscriptions=0;
  const native=async(operation,args)=>{
    calls.push({operation,args});
    if(operation==='peekWidgetNavigation') {
      if(options.peek)return options.peek(pending);
      return pending;
    }
    if(operation==='ackWidgetNavigation') {
      await options.ack?.(args.id);
      if(pending===args.id)pending='';
      return '';
    }
    throw Error('unexpected operation '+operation);
  };
  const api=new Function('iosCall','onIOSEvent',text+';return {bindIOSScheduleWidget};')(
    native,async(topic,callback)=>{subscriptions++;events.set(topic,callback);return()=>events.delete(topic);});
  return {...api,calls,emit:()=>events.get('scheduleWidgetOpen')?.(),
    setPending:id=>{pending=id;},pending:()=>pending,subscriptions:()=>subscriptions};
}
test('cold-start widget intent is acknowledged after the page accepts navigation',async()=>{
  const h=await harness({pending:'cold-1'});let opened=0;
  await h.bindIOSScheduleWidget(()=>{opened++;assert.equal(h.pending(),'cold-1');});
  assert.equal(opened,1);assert.equal(h.pending(),'');
  assert.deepEqual(h.calls.map(call=>call.operation),['peekWidgetNavigation','ackWidgetNavigation']);
});
test('page navigation failure retains the intent and a foreground signal retries it',async()=>{
  const h=await harness({pending:'page-1'});let attempts=0;
  await assert.rejects(h.bindIOSScheduleWidget(()=>{if(++attempts===1)throw Error('page unavailable');}),/page unavailable/);
  assert.equal(h.pending(),'page-1');assert.equal(h.calls.filter(call=>call.operation==='ackWidgetNavigation').length,0);
  h.emit();await turn();assert.equal(attempts,2);assert.equal(h.pending(),'');
});
test('next week travels with the unique click id and legacy links still select this week',async()=>{
  const h=await harness({pending:'next:one'}),weeks=[];
  await h.bindIOSScheduleWidget(next=>{weeks.push(next);});
  h.setPending('two');h.emit();await turn();
  assert.deepEqual(weeks,[true,false]);
  assert.deepEqual(h.calls.filter(c=>c.operation==='ackWidgetNavigation').map(c=>c.args.id),['next:one','two']);
  assert.match(await read('.arkui-x/ios/app/AppDelegate.m'),/isEqualToString:@"\/next"[\s\S]*@"next:"/);
  assert.match(await read('.arkui-x/ios/ScheduleWidget/StudyHelperScheduleWidget.swift'),/entry.nextWeek \? "studyhelper:\/\/schedule\/next"/);
});
test('bridge read failure does not consume the native intent',async()=>{
  let failed=false;
  const h=await harness({pending:'read-1',peek:id=>{if(!failed){failed=true;throw Error('bridge unavailable');}return id;}});
  let opened=0;
  await assert.rejects(h.bindIOSScheduleWidget(()=>{opened++;}),/bridge unavailable/);
  assert.equal(h.pending(),'read-1');assert.equal(opened,0);
  h.emit();await turn();assert.equal(opened,1);assert.equal(h.pending(),'');
});
test('acknowledgement failure keeps a retryable intent rather than losing the click',async()=>{
  let failed=false;
  const h=await harness({pending:'ack-1',ack:()=>{if(!failed){failed=true;throw Error('ack unavailable');}}});
  let opened=0;
  await assert.rejects(h.bindIOSScheduleWidget(()=>{opened++;}),/ack unavailable/);
  assert.equal(h.pending(),'ack-1');
  h.emit();await turn();assert.equal(h.pending(),'');assert.equal(opened,2);
});
test('acknowledging an old click cannot erase a newer click arriving during navigation',async()=>{
  const h=await harness({pending:'old'});let opened=0;
  await h.bindIOSScheduleWidget(()=>{if(++opened===1){h.setPending('new');h.emit();}});
  assert.equal(opened,2);assert.equal(h.pending(),'');
  assert.deepEqual(h.calls.filter(call=>call.operation==='ackWidgetNavigation').map(call=>call.args.id),['old','new']);
});
test('concurrent foreground signals share the in-flight read and do not open the same intent repeatedly',async()=>{
  const gate=deferred();let reads=0;
  const h=await harness({pending:'one',peek:id=>++reads===1?gate.promise:id});let opened=0;
  const bind=h.bindIOSScheduleWidget(()=>{opened++;});await turn();
  h.emit();h.emit();h.emit();gate.resolve('one');await bind;await turn();
  assert.equal(opened,1);assert.equal(reads,2);assert.equal(h.pending(),'');
});
test('rebinding uses the current page callback while keeping a single native event listener',async()=>{
  const h=await harness();let old=0,current=0;
  await h.bindIOSScheduleWidget(()=>{old++;});
  h.setPending('rebind');await h.bindIOSScheduleWidget(()=>{current++;});
  assert.equal(h.subscriptions(),1);assert.equal(old,0);assert.equal(current,1);
});


test('native intent storage uses identifiers, migrates old flags and clears only matching acknowledged requests',async()=>{
  const delegate=await read('.arkui-x/ios/app/AppDelegate.m');
  const native=await read('.arkui-x/ios/app/StudyHelperIOSBridge.mm');
  assert.match(delegate,/setObject:NSUUID.UUID.UUIDString forKey:@"StudyHelperOpenSchedule"/);
  const peek=native.slice(native.indexOf('isEqualToString:@"peekWidgetNavigation"'),native.indexOf('isEqualToString:@"ackWidgetNavigation"'));
  assert.match(peek,/NSNumber.class/);assert.doesNotMatch(peek,/removeObjectForKey/);
  const ack=native.slice(native.indexOf('isEqualToString:@"ackWidgetNavigation"'),native.indexOf('isEqualToString:@"back"'));
  assert.match(ack,/isEqualToString:identifier/);assert.match(ack,/removeObjectForKey:@"StudyHelperOpenSchedule"/);
  assert.match(native,/addObserverForName:UIApplicationDidBecomeActiveNotification/);
  assert.match(native,/removeObserver:self.foregroundObserver/);
});
test('iOS widget renders shared overlap details, exposes full accessible text and limits cards to available height',async()=>{
  const widget=await read('.arkui-x/ios/ScheduleWidget/StudyHelperScheduleWidget.swift');
  const android=await read('.arkui-x/android/app/src/main/java/com/hdukk/studyhelper/ScheduleWidgetRenderer.java');
  const shared=await read('entry/src/main/ets/services/ScheduleWidgetData.ets');
  assert.match(android,/optString\("details"\)/);assert.match(shared,/more: block.courses.length - 1, details/);
  assert.match(widget,/let details: String\?/);assert.match(widget,/Text\(block.courseDetails\)/);
  assert.match(widget,/Text\(block.courseTitles\)/);assert.match(widget,/\.accessibilityLabel/);
  assert.match(widget,/geometry.size.height - 34/);assert.match(widget,/blocks.prefix\(count\)/);
  assert.match(widget,/snapshot == nil \{ return "打开学伴同步课表"/);
});
