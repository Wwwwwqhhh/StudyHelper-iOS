import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { spawnSync } from 'node:child_process';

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
test('iOS weekly widget renders shared overlap details and exposes full accessible text',async()=>{
  const widget=await read('.arkui-x/ios/ScheduleWidget/StudyHelperScheduleWidget.swift');
  const android=await read('.arkui-x/android/app/src/main/java/com/hdukk/studyhelper/ScheduleWidgetRenderer.java');
  const shared=await read('entry/src/main/ets/services/ScheduleWidgetData.ets');
  assert.match(android,/optString\("details"\)/);assert.match(shared,/more: block.courses.length - 1, details/);
  assert.match(widget,/let details: String\?/);assert.match(widget,/Text\(block.courseDetails\)/);
  assert.match(widget,/\.accessibilityLabel/);
  assert.match(widget,/snapshot == nil \{ return "打开学伴同步课表"/);
});

test('native stacked timetable covers every configured section and ignores the legacy page selection', async t => {
  const compiler = spawnSync('swift', ['--version'], {encoding:'utf8', timeout:15000});
  if (compiler.error?.code === 'ENOENT') return t.skip('Swift toolchain is unavailable on this host');
  assert.equal(compiler.status, 0, compiler.stderr);
  const widget = await read('.arkui-x/ios/ScheduleWidget/StudyHelperScheduleWidget.swift');
  const selection = widget.slice(widget.indexOf('private enum WeekSelection'), widget.indexOf('@available'));
  const model = widget.slice(widget.indexOf('private struct Period:'), widget.indexOf('struct ScheduleProvider:'));
  const program = `import Foundation
protocol TimelineEntry { var date: Date { get } }
${selection}
${model}
let slot = Int.random(in: 1000000...2000000)
let key = WeekSelection.key(false, slot) + ".page"
UserDefaults.standard.set(999, forKey: key)
defer { UserDefaults.standard.removeObject(forKey: key) }
let date = ISO8601DateFormatter().date(from: "2026-12-31T04:00:00Z")!
for total in [8, 12, 17, 18, 24, 30] {
    let periods = (1...total).map { Period(section: $0, startTime: "08:00", endTime: "08:45") }
    let snapshot = Snapshot(version: 1, startDate: "2026-12-28", term: "test", periods: periods,
                            weeks: [], firstWeek: nil, lastWeek: nil)
    var covered: [Int] = []
    for segment in 1...5 {
        let entry = ScheduleEntry(date: date, snapshot: snapshot, slot: slot, segment: segment)
        if entry.hasSegmentRows {
            let first = entry.firstRow(6), last = entry.lastRow(6)
            precondition(first <= last && last - first < 6)
            precondition(entry.firstRow(2) == first && entry.lastRow(2) == last)
            precondition(entry.pageCount(6) == 1 && entry.page(6) == 0)
            covered += Array(first...last)
        }
    }
    precondition(covered == Array(1...total), "Sections lost or duplicated for \\(total)")
    let all = ScheduleEntry(date: date, snapshot: snapshot, slot: slot)
    precondition(all.rows == total && all.pageCount(6) == (total + 5) / 6)
    precondition(all.lastRow(6) == total)
}
private let crossing = CourseBlock(day: 0, first: 5, last: 14, title: "test", room: "", more: 0,
                           fill: "#DEEAD6", ink: "#294B34", details: nil)
private let snapshot = Snapshot(version: 1, startDate: "2026-12-28", term: "test", periods: [],
                        weeks: [CourseWeek(week: 1, blocks: [crossing])], firstWeek: nil, lastWeek: nil)
for segment in 1...3 {
    let entry = ScheduleEntry(date: date, snapshot: snapshot, slot: slot, segment: segment)
    precondition(entry.rows == 14 && entry.hasSegmentCourses)
}
precondition(ScheduleEntry(date: date, snapshot: nil, slot: slot, segment: 999).segment == 5)
precondition(ScheduleEntry(date: date, snapshot: nil, slot: slot, segment: -1).segment == 0)
print("Stacked section coverage passed")
`;
  const result = spawnSync('swift', ['-'], {input:program, encoding:'utf8', timeout:90000});
  assert.equal(result.status, 0, result.stderr || result.error?.message);
  assert.match(result.stdout, /Stacked section coverage passed/);
});
