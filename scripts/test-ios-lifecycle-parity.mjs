import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { stripTypeScriptTypes } from 'node:module';

const root=new URL('../',import.meta.url);
const source=path=>readFile(new URL(path,root),'utf8');
const turn=()=>new Promise(resolve=>setImmediate(resolve));
const deferred=()=>{let resolve,reject;const promise=new Promise((yes,no)=>{resolve=yes;reject=no;});return {promise,resolve,reject};};
async function captureHarness(overrides={}) {
  const text=(await source('entry/src/main/ets/services/IOSSpeechCapture.js'))
    .replace(/^import .*;\r?\n/gm,'').replace(/^export /gm,'');
  const events=new Map(),calls=[];
  const api=new Function('util','iosCall','onIOSEvent','Date',text+';return {createIOSSpeechCapture};')(
    {Base64Helper:class{decodeSync(value){return new Uint8Array(Buffer.from(value,'base64'));}}},
    async(operation,args)=>{calls.push({operation,args});return overrides.call?.(operation,args);},
    async(topic,callback)=>{
      await overrides.subscribe?.(topic);
      events.set(topic,callback);return()=>events.delete(topic);
    },{now:()=>1000});
  return {...api,events,calls};
}
test('cancel while registering PCM removes the late subscription and never starts native recording',async()=>{
  const gate=deferred();
  const h=await captureHarness({subscribe:()=>gate.promise});
  const capture=h.createIOSSpeechCapture();const start=capture.start(()=>assert.fail('stale audio'));
  await turn();await capture.stop();gate.resolve();await start;
  assert.equal(h.events.size,0);assert.deepEqual(h.calls,[]);
});
test('error subscription failure releases the already registered PCM callback',async()=>{
  const h=await captureHarness({subscribe:async topic=>{if(topic.endsWith('-error'))throw Error('subscription failed');}});
  const capture=h.createIOSSpeechCapture();
  await assert.rejects(capture.start(()=>{}),/subscription failed/);
  assert.equal(h.events.size,0);assert.deepEqual(h.calls,[]);
});
test('cancel during native startup stops the old token and suppresses its late audio',async()=>{
  const gate=deferred();
  const h=await captureHarness({call:operation=>operation==='captureStart'?gate.promise:undefined});
  const capture=h.createIOSSpeechCapture(),frames=[];
  const start=capture.start(buffer=>frames.push(buffer));await turn();
  const token=h.calls[0].args.token,old=h.events.get(token);
  await capture.stop();gate.resolve();await start;old('AQI=');
  assert.deepEqual(frames,[]);assert.equal(h.events.size,0);
  assert.ok(h.calls.filter(call=>call.operation==='captureStop').every(call=>call.args.token===token));
});
test('two recorders started in the same millisecond have distinct native tokens',async()=>{
  const h=await captureHarness(),one=h.createIOSSpeechCapture(),two=h.createIOSSpeechCapture();
  await one.start(()=>{});await two.start(()=>{});
  const tokens=h.calls.filter(call=>call.operation==='captureStart').map(call=>call.args.token);
  assert.equal(new Set(tokens).size,2);
  await one.stop();await two.stop();assert.equal(h.events.size,0);
});
test('interrupted capture preserves the native stop barrier before allowing another start',async()=>{
  const gate=deferred();let failStop=true;
  const h=await captureHarness({call:operation=>operation==='captureStop'&&failStop?gate.promise:undefined});
  const capture=h.createIOSSpeechCapture(),errors=[];
  await capture.start(()=>{},message=>errors.push(message));
  const token=h.calls[0].args.token;
  h.events.get(token+'-error')('设备切换');
  let stopped=false;const stop=capture.stop().then(()=>{stopped=true;});
  const restart=capture.start(()=>{});await turn();
  assert.equal(stopped,false);assert.equal(h.calls.filter(call=>call.operation==='captureStart').length,1);
  gate.resolve();await stop;await restart;
  assert.deepEqual(errors,['设备切换']);assert.equal(h.calls.filter(call=>call.operation==='captureStart').length,2);
  failStop=false;await capture.stop();
});
test('invalid PCM ends the capture once and removes both event subscriptions',async()=>{
  const h=await captureHarness(),capture=h.createIOSSpeechCapture(),errors=[];
  await capture.start(()=>assert.fail('odd length PCM must not reach recognition'),message=>errors.push(message));
  const token=h.calls[0].args.token,old=h.events.get(token);
  old(JSON.stringify({sequence:1,pcm:'AQ=='}));old(JSON.stringify({sequence:1,pcm:'AQ=='}));await capture.stop();
  assert.equal(errors.length,1);assert.equal(h.events.size,0);
  assert.equal(h.calls.filter(call=>call.operation==='captureStop').length,1);
});

test('normal iOS stop drains queued frames and deduplicates frames also received as live events',async()=>{
  const gate=deferred(),h=await captureHarness({call:operation=>operation==='captureStop'?gate.promise:undefined});
  const capture=h.createIOSSpeechCapture(),live=[],tail=[];
  assert.equal(capture.drainsOnStop,true);
  await capture.start(buffer=>live.push([...new Uint8Array(buffer)]));
  const token=h.calls[0].args.token,emit=h.events.get(token);
  emit(JSON.stringify({sequence:1,pcm:'AQI='}));
  const stop=capture.stop(buffer=>tail.push([...new Uint8Array(buffer)]));
  assert.equal(h.calls.at(-1).args.afterSequence,1);
  emit(JSON.stringify({sequence:2,pcm:'AwQ='}));
  gate.resolve([{sequence:2,pcm:'AwQ='},{sequence:3,pcm:'BQY='}]);await stop;
  assert.deepEqual(live,[[1,2]]);assert.deepEqual(tail,[[3,4],[5,6]]);assert.equal(h.events.size,0);
});
test('cancelling an iOS stop discards late tail data and removes its subscribers',async()=>{
  const gate=deferred(),h=await captureHarness({call:operation=>operation==='captureStop'?gate.promise:undefined});
  const capture=h.createIOSSpeechCapture();await capture.start(()=>{});
  const finish=capture.stop(()=>assert.fail('cancelled tail'));
  const cancel=capture.stop();gate.resolve([{sequence:1,pcm:'AQI='}]);
  await finish;await cancel;assert.equal(h.events.size,0);
});
test('missing tail frames fail explicitly rather than returning a complete-looking recording',async()=>{
  const h=await captureHarness({call:operation=>operation==='captureStop'?[{sequence:2,pcm:'AQI='}]:undefined});
  const capture=h.createIOSSpeechCapture();await capture.start(()=>{});
  await assert.rejects(capture.stop(()=>assert.fail('missing leading frame')),/音频帧缺失/);
  assert.equal(h.events.size,0);
});
test('malformed stop replies reject and release all iOS capture subscriptions',async()=>{
  const h=await captureHarness({call:operation=>operation==='captureStop'?null:undefined});
  const capture=h.createIOSSpeechCapture();await capture.start(()=>{});
  await assert.rejects(capture.stop(()=>{}),/尾帧交接失败/);assert.equal(h.events.size,0);
});

test('native stop history is bounded and reports gaps, and iOS wrapper does not cancel an active drain',async()=>{
  const native=await source('.arkui-x/ios/app/StudyHelperAudioCapture.mm');
  assert.match(native,/retainedBytes > 64000/);assert.match(native,/sequence < delivery->frames.begin\(\)->first - 1/);
  assert.match(native,/frame.first > sequence/);
  const wrapper=await source('entry/src/main/ets/services/NativeSpeechDependencies.ets');
  assert.match(wrapper,/await capture.stop\(onTail\)/);
  assert.doesNotMatch(wrapper,/if \(revision !== this.generation\) await capture.stop\(\)/);
});

test('actual platform wrapper preserves Android/Harmony late-start cleanup without cancelling an iOS drain',async()=>{
  const text=await source('entry/src/main/ets/services/NativeSpeechDependencies.ets');
  const body=text.slice(text.indexOf('class PlatformSpeechCapture'),text.indexOf('export function nativeSpeechDependencies'))
    .replace(/await import\('([^']+)'\)/g,'await load("$1")');
  const code=stripTypeScriptTypes(body,{mode:'transform'});
  for(const platform of ['ios','android','harmony']){
    const gate=deferred();let stops=0;
    const recorder={start:()=>gate.promise,stop:async()=>{stops++;}};
    const Wrapper=new Function('currentPlatform','load',code+';return PlatformSpeechCapture;')(
      ()=>platform,async()=>({createIOSSpeechCapture:()=>recorder,NativeSpeechCapture:class{constructor(){return recorder;}}}));
    const capture=new Wrapper(),start=capture.start(()=>{});await turn();
    await capture.stop(()=>{});gate.resolve();await start;
    assert.equal(stops,platform==='ios'?1:2,platform);
  }
});

async function bridgeHarness(options={}) {
  const methods={},registrations=[],calls=[];
  const text=(await source('entry/src/main/ets/services/IOSBridge.js')).replace(/^import .*;\r?\n/gm,'').replace(/^export /gm,'');
  const channel={
    registerMethod:async({name,method})=>{registrations.push(name);await options.register?.(name);methods[name]=method;},
    callMethod:(method,payload)=>{calls.push({method,payload});return options.call ? options.call(method,payload) : Promise.resolve('accepted');}
  };
  const api=new Function('bridge',text+';return {iosCall,onIOSEvent};')({createBridge:()=>channel});
  return {...api,methods,registrations,calls};
}
test('failed bridge callback registration retries only the failed method',async()=>{
  let fail=true;
  const h=await bridgeHarness({register:async name=>{if(name==='iosEvent'&&fail){fail=false;throw Error('first registration failed');}}});
  await assert.rejects(h.onIOSEvent('test',()=>{}),/first registration failed/);
  const off=await h.onIOSEvent('test',()=>{});
  assert.deepEqual(h.registrations,['iosResponse','iosEvent','iosEvent']);off();
});
test('malformed native messages do not break later valid results',async()=>{
  const h=await bridgeHarness(),pending=h.iosCall('speechOpen');await turn();
  for(const value of ['invalid JSON','null','[]','{}','{"id":"1","ok":"false"}']) {
    assert.doesNotThrow(()=>h.methods.iosResponse(value));assert.doesNotThrow(()=>h.methods.iosEvent(value));
  }
  const id=JSON.parse(h.calls[0].payload).id;
  h.methods.iosResponse(JSON.stringify({id,ok:true,value:'stream-1'}));
  assert.equal(await pending,'stream-1');
});

test('a speech stream delivered after timeout is closed instead of leaking its model',async()=>{
  const h=await bridgeHarness();
  await assert.rejects(h.iosCall('speechOpen',{directory:'/model'},5),/超时/);
  const original=JSON.parse(h.calls.find(call=>call.method==='request').payload);
  h.methods.iosResponse(JSON.stringify({id:original.id,ok:true,value:'orphan-stream'}));
  await turn();
  const cleanup=JSON.parse(h.calls.filter(call=>call.method==='request').at(-1).payload);
  assert.equal(cleanup.operation,'speechClose');assert.deepEqual(cleanup.args,{handle:'orphan-stream'});
  h.methods.iosResponse(JSON.stringify({id:cleanup.id,ok:true,value:''}));await turn();
});
test('a model prepared after timeout releases only its native cache reference',async()=>{
  const h=await bridgeHarness();
  await assert.rejects(h.iosCall('speechPrepare',{directory:'/model'},5),/超时/);
  const original=JSON.parse(h.calls.find(call=>call.method==='request').payload);
  h.methods.iosResponse(JSON.stringify({id:original.id,ok:true,value:''}));await turn();
  const cleanup=JSON.parse(h.calls.filter(call=>call.method==='request').at(-1).payload);
  assert.equal(cleanup.operation,'speechRelease');
  h.methods.iosResponse(JSON.stringify({id:cleanup.id,ok:true,value:''}));await turn();
});

test('an image delivered after timeout is deleted using the original sandbox root and only once',async()=>{
  const h=await bridgeHarness(),args={root:'/private',camera:false};
  const pending=h.iosCall('pickImage',args,5),failed=assert.rejects(pending,/超时/);
  await turn();const request=JSON.parse(h.calls.find(call=>call.method==='request').payload);
  args.root='/changed-after-start';await failed;
  const path='file:///private/wrong-question-images/old.jpg';
  h.methods.iosResponse(JSON.stringify({id:request.id,ok:true,value:path}));await turn();
  const cleanup=JSON.parse(h.calls.filter(call=>call.method==='request').at(-1).payload);
  assert.equal(cleanup.operation,'removeImage');assert.deepEqual(cleanup.args,{root:'/private',path});
  h.methods.iosResponse(JSON.stringify({id:cleanup.id,ok:true,value:''}));await turn();
  const before=h.calls.length;
  h.methods.iosResponse(JSON.stringify({id:request.id,ok:true,value:path}));await turn();
  assert.equal(h.calls.length,before);
});
test('cleaning up an expired image does not delete or replace a later successful selection',async()=>{
  const h=await bridgeHarness();
  await assert.rejects(h.iosCall('pickImage',{root:'/private',camera:false},5),/超时/);
  const old=JSON.parse(h.calls.find(call=>call.method==='request').payload);
  const current=h.iosCall('pickImage',{root:'/private',camera:false});await turn();
  const recent=JSON.parse(h.calls.filter(call=>call.method==='request').at(-1).payload);
  h.methods.iosResponse(JSON.stringify({id:old.id,ok:true,value:'file:///private/wrong-question-images/old.png'}));
  await turn();const cleanup=JSON.parse(h.calls.filter(call=>call.method==='request').at(-1).payload);
  const newPath='file:///private/wrong-question-images/new.png';
  h.methods.iosResponse(JSON.stringify({id:recent.id,ok:true,value:newPath}));
  h.methods.iosResponse(JSON.stringify({id:cleanup.id,ok:true,value:''}));
  assert.equal(await current,newPath);assert.ok(cleanup.args.path.endsWith('/old.png'));
});
test('an expired cancelled or failed image selection does not issue a deletion',async()=>{
  const h=await bridgeHarness();
  await assert.rejects(h.iosCall('pickImage',{root:'/private'},5),/超时/);
  const first=JSON.parse(h.calls.find(call=>call.method==='request').payload),before=h.calls.length;
  h.methods.iosResponse(JSON.stringify({id:first.id,ok:true,value:null}));await turn();
  assert.equal(h.calls.length,before);
  await assert.rejects(h.iosCall('pickImage',{root:'/private'},5),/超时/);
  const second=JSON.parse(h.calls.filter(call=>call.method==='request').at(-1).payload),after=h.calls.length;
  h.methods.iosResponse(JSON.stringify({id:second.id,ok:false,error:'cancelled'}));await turn();
  assert.equal(h.calls.length,after);
});
test('closing the native bridge rejects pending operations, notifies active audio and prevents new requests',async()=>{
  const h=await bridgeHarness(),errors=[];
  await h.onIOSEvent('capture-1-error',message=>errors.push(message));
  const first=h.iosCall('speechOpen'),second=h.iosCall('pickKnowledge');
  const failed=[assert.rejects(first,/原生页面已关闭/),assert.rejects(second,/原生页面已关闭/)];
  await turn();const before=h.calls.length;
  h.methods.iosEvent(JSON.stringify({topic:'__bridgeClosed',value:''}));
  await Promise.all(failed);
  assert.equal(errors.length,1);
  await assert.rejects(h.iosCall('captureStart'),/原生页面已关闭/);
  assert.equal(h.calls.length,before);
  h.methods.iosEvent(JSON.stringify({topic:'capture-1-error',value:'late'}));
  assert.equal(errors.length,1);
});

test('closing during callback registration prevents a queued request from being sent afterward',async()=>{
  const gate=deferred(),h=await bridgeHarness({register:name=>name==='iosResponse'?gate.promise:undefined});
  const pending=h.iosCall('captureStart');const failed=assert.rejects(pending,/原生页面已关闭/);
  await turn();h.methods.iosEvent(JSON.stringify({topic:'__bridgeClosed',value:''}));
  gate.resolve();await failed;assert.deepEqual(h.calls,[]);
});
test('synchronous native bridge exceptions reject promptly and leave no timeout cancellation behind',async()=>{
  const h=await bridgeHarness({call:()=>{throw Error('native disconnected');}});
  await assert.rejects(h.iosCall('pickKnowledge',{},5),/native disconnected/);
  await new Promise(resolve=>setTimeout(resolve,15));
  assert.equal(h.calls.length,1);assert.equal(h.calls[0].method,'request');
});
test('synchronous native cancellation failures do not prevent timeout rejection',async()=>{
  const h=await bridgeHarness({call:method=>{if(method==='cancelRequest')throw Error('closed');return Promise.resolve('accepted');}});
  await assert.rejects(h.iosCall('missing',{},5),/超时/);await turn();
  assert.equal(h.calls.at(-1).method,'cancelRequest');
});


test('native image picker preserves originals, shares the 32 MiB limit and scopes async completion by request ID',async()=>{
  const native=await source('.arkui-x/ios/app/StudyHelperIOSBridge.mm');
  const android=await source('.arkui-x/android/app/src/main/java/com/hdukk/studyhelper/WrongQuestionBridge.java');
  const harmony=await source('entry/src/main/ets/services/HarmonyWrongQuestionImages.js');
  for(const value of [native,android,harmony])assert.match(value,/32\s*\*\s*1024\s*\*\s*1024/);
  assert.match(native,/PHPickerViewControllerDelegate/);
  assert.doesNotMatch(native,/requestAuthorizationForAccessLevel|UIImagePickerControllerSourceTypePhotoLibrary/);
  assert.match(native,/loadFileRepresentationForTypeIdentifier/);
  assert.match(native,/storeImageData:bytes root:root/);
  assert.match(native,/presentationControllerDidDismiss:/);
  assert.match(native,/completePicker:knowledge \? files : files.firstObject error:error requestID:requestID/);
  assert.match(native,/isEqualToString:requestID/);
  const project=await source('.arkui-x/ios/app.xcodeproj/project.pbxproj');
  assert.match(project,/PhotosUI/);assert.match(project,/ImageIO/);
});
test('native file cancellation is checked before and during reads and around private image writes',async()=>{
  const native=await source('.arkui-x/ios/app/StudyHelperIOSBridge.mm');
  const reading=native.slice(native.indexOf('- (NSData *)readURL:'),native.indexOf('- (void)documentPicker:',native.indexOf('- (NSData *)readURL:')));
  assert.match(reading,/maximum:\(NSUInteger\)maximum request:\(SHIOSRequest \*\)request/);
  assert.ok(reading.indexOf('continueFileRequest:request')<reading.indexOf('startAccessingSecurityScopedResource'));
  const loop=reading.slice(reading.indexOf('while ((count ='));
  assert.ok(loop.indexOf('continueFileRequest:request')<loop.indexOf('appendBytes:buffer'));
  assert.match(reading,/@finally \{ \[stream close\]/);
  assert.match(reading,/stopAccessingSecurityScopedResource/);
  assert.match(reading,/data.length != size.unsignedLongLongValue/);
  const image=native.slice(native.indexOf('- (NSString *)storeImageData:'),native.indexOf('- (void)finishImage:'));
  assert.match(image,/request:\(SHIOSRequest \*\)request/);
  assert.ok(image.indexOf('continueFileRequest:request')<image.indexOf('CGImageSourceCreateWithData'));
  assert.match(image,/writeToFile:path[\s\S]*continueFileRequest:request[\s\S]*removeItemAtPath:path/);
  const camera=native.slice(native.indexOf('- (void)imagePickerController:(UIImagePickerController *)picker didFinishPickingMediaWithInfo:'));
  assert.ok(camera.indexOf('continueFileRequest:request')<camera.indexOf('UIImageJPEGRepresentation'));
});
test('native microphone changes compare actual input identities and unregister route observers on stop',async()=>{
  const native=await source('.arkui-x/ios/app/StudyHelperAudioCapture.mm');
  const helper=native.slice(native.indexOf('InputRouteIdentifiers('),native.indexOf('struct CaptureDelivery'));
  assert.match(helper,/route.inputs/);assert.match(helper,/port.UID/);assert.doesNotMatch(helper,/route.outputs/);
  assert.match(helper,/sortedArrayUsingSelector/);
  assert.match(native,/addObserverForName:AVAudioSessionRouteChangeNotification/);
  assert.match(native,/isEqualToArray:InputRouteIdentifiers\(session.currentRoute\)/);
  assert.match(native,/removeObserver:_routeObserver/);
  assert.match(native,/_engine.isRunning && format.sampleRate == source.sampleRate && format.channelCount == source.channelCount/);
});
test('native audio has a bounded delivery queue, an autorelease pool, and hardware exception handling',async()=>{
  const native=await source('.arkui-x/ios/app/StudyHelperAudioCapture.mm');
  assert.match(native,/@autoreleasepool/);assert.match(native,/@catch \(NSException/);
  assert.match(native,/pending\.fetch_add\(count\) \+ count > 64000/);
  assert.match(native,/hardware.sampleRate > 0/);
});
test('native background and memory-pressure recovery use real background events and keep cleanup operations runnable',async()=>{
  const audio=await source('.arkui-x/ios/app/StudyHelperAudioCapture.mm');
  const bridge=await source('.arkui-x/ios/app/StudyHelperIOSBridge.mm');
  assert.match(audio,/addObserverForName:UIApplicationDidEnterBackgroundNotification/);
  assert.doesNotMatch(audio,/addObserverForName:UIApplicationWillResignActiveNotification/);
  assert.match(bridge,/UIApplicationDidReceiveMemoryWarningNotification/);
  assert.match(bridge,/request.cancelled = YES/);
  assert.match(bridge,/&& !cleanupOperation/);
  assert.match(bridge,/cancelledCleanup:/);
  assert.match(bridge,/discardSpeechResult:result operation:operation engine:engine/);
  assert.match(bridge,/emit:@"__bridgeClosed"/);
});
test('widget cold and warm links reuse one root controller and the template navigation bar is hidden',async()=>{
  const delegate=await source('.arkui-x/ios/app/AppDelegate.m');
  assert.match(delegate,/launchOptions\[UIApplicationLaunchOptionsURLKey\]/);
  assert.equal((delegate.match(/\[EntryEntryAbilityViewController alloc\]/g)||[]).length,1);
  assert.doesNotMatch(delegate,/pushViewController|handleOpenUrlWithBundleName/);
  assert.match(delegate,/setNavigationBarHidden:YES/);
  const route=delegate.slice(delegate.indexOf('- (BOOL)routeStudyHelperURL:'));
  assert.match(route,/StudyHelperOpenSchedule/);
});
test('widget includes configured periods and course sections and refreshes both week widgets',async()=>{
  const widget=await source('.arkui-x/ios/ScheduleWidget/StudyHelperScheduleWidget.swift');
  assert.match(widget,/let configured = snapshot\?\.periods\.map/);
  assert.match(widget,/return max\(8, max\(configured, blocks.map/);
  assert.match(widget,/entry.startTime\(block.first\)/);assert.match(widget,/entry.endTime\(block.last\)/);
  assert.match(widget,/entry.dayLabel\(day\)/);assert.match(widget,/WidgetBundle/);
  assert.match(widget,/ScheduleProvider\(nextWeek: true\)/);
  assert.match(widget,/to: focusDate/);
  const reloader=await source('.arkui-x/ios/app/StudyHelperWidgetReloader.swift');
  assert.match(reloader,/ofKind: "StudyHelperSchedule"/);assert.match(reloader,/ofKind: "StudyHelperNextWeekSchedule"/);
  assert.match(reloader,/for segment in 1\.\.\.5/);
  assert.ok(reloader.includes('"StudyHelperScheduleSegment.\\(segment)"'));
});
