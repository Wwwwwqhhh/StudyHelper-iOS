import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { resolveRuntimePlatform, requireRuntimePlatform } from '../entry/src/main/ets/services/RuntimePlatform.js';

const root = new URL('../entry/src/main/ets/services/', import.meta.url);
const source = name => readFile(new URL(name, root), 'utf8');

async function router(name, exports, extra = {}) {
  const loaded = [], calls = [];
  let text = (await source(name)).replace(/^import .*;\r?\n/gm, '')
    .replace(/^export /gm, '').replace(/import\('([^']+)'\)/g, 'load("$1")');
  const load = async module => {
    loaded.push(module);
    return Object.fromEntries(['pickFile','pickFiles','pickImage','removeImage','backgroundApp'].map(method =>
      [method, async (...args) => { calls.push({ method, args }); return method; }]).concat([
      ['localBackend', { platform: module }]
    ]));
  };
  const result = new Function('requireRuntimePlatform','load', ...Object.keys(extra),
    text + `\nreturn {${exports.join(',')}};`)(requireRuntimePlatform,load,...Object.values(extra));
  return { ...result, loaded, calls };
}
test('recognizes actual iOS and iPadOS names and rejects unknown systems', () => {
  for (const value of ['iOS 18.1','iPadOS 18.1','iPhone OS 16.0','ios']) assert.equal(resolveRuntimePlatform(value),'ios');
  for (const value of ['Android 15','Android-14']) assert.equal(resolveRuntimePlatform(value),'android');
  for (const value of ['HarmonyOS 6.0','OpenHarmony-5.0']) assert.equal(resolveRuntimePlatform(value),'harmony');
  for (const value of ['',undefined,'Windows','Darwin','macOS','notAndroid','AndroidFake']) assert.equal(resolveRuntimePlatform(value),'unsupported');
  for (const value of [true,false,undefined,'windows','unsupported']) assert.throws(()=>requireRuntimePlatform(value));
});
for (const platform of ['ios','android','harmony']) {
  test(`${platform}: attachments, documents and images select only their own modules`, async () => {
    const attachment = await router('NativeChatAttachment.js',['pickChatAttachment']);
    const knowledge = await router('NativeKnowledgeFiles.js',['pickKnowledgeFiles']);
    const images = await router('NativeWrongQuestionImages.js',['pickWrongQuestionImage','removeWrongQuestionImage','backgroundStudyHelper']);
    await attachment.pickChatAttachment({},platform);
    await knowledge.pickKnowledgeFiles({},platform);
    const context={moveAbilityToBackground:async()=>{}};
    await images.pickWrongQuestionImage(context,platform,true);
    await images.removeWrongQuestionImage(context,platform,'image');
    await images.backgroundStudyHelper(context,platform);
    const expected={ios:'IOS',android:'Android',harmony:'Harmony'}[platform];
    const modules=[...attachment.loaded,...knowledge.loaded,...images.loaded];
    assert.ok(modules.length >= 4);
    for(const name of modules) assert.ok(name.startsWith('./'+expected),name);
  });
  test(`${platform}: local engine selects its own module and prevents cached engine reuse across platforms`, async()=>{
    const loader=await router('NativeSpeechLoader.js',['loadSystemSpeech','prepareLocalSpeech','releaseLocalSpeech'],{
      createLocalSpeechRuntime:backend=>({prepare:async()=>{},createSession:()=>backend,release:async()=>{}})
    });
    const session=await loader.loadSystemSpeech(platform,'/model');
    assert.match(session.platform,new RegExp('/'+{ios:'IOS',android:'Android',harmony:'Harmony'}[platform]+'LocalSpeech'));
    await loader.prepareLocalSpeech(platform,'/model');
    assert.equal(loader.loaded.length,1);
    await assert.rejects(loader.loadSystemSpeech(platform==='ios'?'harmony':'ios','/model'),/平台已变化/);
    await assert.rejects(loader.loadSystemSpeech('unsupported','/model'),/当前平台/);
    assert.equal(loader.loaded.length,1);
  });
}
test('unknown platforms fail before any native import',async()=>{
  for(const [file,method,args] of [
    ['NativeChatAttachment.js','pickChatAttachment',[{},'unsupported']],
    ['NativeKnowledgeFiles.js','pickKnowledgeFiles',[{},'unsupported']],
    ['NativeWrongQuestionImages.js','pickWrongQuestionImage',[{},'unsupported',true]],
    ['NativeWrongQuestionImages.js','removeWrongQuestionImage',[{},'unsupported','image']],
    ['NativeWrongQuestionImages.js','backgroundStudyHelper',[{},'unsupported']]
  ]) {
    const instance=await router(file,[method]);
    await assert.rejects(instance[method](...args),/当前平台/);
    assert.deepEqual(instance.loaded,[]);
  }
});

async function iosBridgeHarness() {
  const methods={},sent=[],cancelled=[];
  const channel={registerMethod:async({name,method})=>{methods[name]=method;},
    callMethod:async(name,payload)=>{
      if(name==='cancelRequest')cancelled.push(payload);else sent.push(JSON.parse(payload));
      return 'accepted';
    }};
  const text=(await source('IOSBridge.js')).replace(/^import .*;\r?\n/gm,'').replace(/^export /gm,'');
  const api=new Function('bridge',text+';return {iosCall,onIOSEvent};')({createBridge:name=>{
    assert.equal(name,'StudyHelperIOS');return channel;
  }});
  return {...api,sent,methods,cancelled};
}
const tick=()=>new Promise(resolve=>setImmediate(resolve));
test('iOS bridge matches out-of-order replies and propagates native errors',async()=>{
  const h=await iosBridgeHarness();
  const first=h.iosCall('speechOpen',{directory:'/model'}), second=h.iosCall('pickKnowledge');
  await tick();
  const [a,b]=h.sent;
  h.methods.iosResponse(JSON.stringify({id:b.id,ok:true,value:[{name:'course.txt'}]}));
  assert.deepEqual(await second,[{name:'course.txt'}]);
  const rejection=assert.rejects(first,/缺少模型/);
  h.methods.iosResponse(JSON.stringify({id:a.id,ok:false,error:'缺少模型'}));
  await rejection;
});
test('iOS bridge times out without consuming a later request and removes event subscriptions',async()=>{
  const h=await iosBridgeHarness();
  await assert.rejects(h.iosCall('missing',{},5),/超时/);
  assert.deepEqual(h.cancelled,[h.sent[0].id]);
  const values=[];
  const off=await h.onIOSEvent('capture',v=>values.push(v));
  h.methods.iosEvent(JSON.stringify({topic:'capture',value:'pcm'}));
  off();
  h.methods.iosEvent(JSON.stringify({topic:'capture',value:'old'}));
  assert.deepEqual(values,['pcm']);
});
test('iOS capture streams PCM, propagates interruption, and drops frames after stop',async()=>{
  const events=new Map(),native=[];
  const text=(await source('IOSSpeechCapture.js')).replace(/^import .*;\r?\n/gm,'').replace(/^export /gm,'');
  const util={Base64Helper:class{decodeSync(encoded){return new Uint8Array(Buffer.from(encoded,'base64'));}}};
  const {createIOSSpeechCapture}=new Function('util','iosCall','onIOSEvent',text+';return {createIOSSpeechCapture};')(
    util,async(op,args)=>{native.push({op,args});},async(topic,callback)=>{events.set(topic,callback);return()=>events.delete(topic);});
  const pcm=[],errors=[],capture=createIOSSpeechCapture();
  await capture.start(buffer=>pcm.push([...new Uint8Array(buffer)]),message=>errors.push(message));
  const token=native[0].args.token;
  const old=events.get(token);
  old(JSON.stringify({sequence:1,pcm:Buffer.from([1,2,3,4]).toString('base64')}));
  events.get(token+'-error')('录音被中断');
  assert.deepEqual(pcm,[[1,2,3,4]]);assert.deepEqual(errors,['录音被中断']);
  await capture.stop();old('AQI=');
  assert.deepEqual(pcm,[[1,2,3,4]]);assert.equal(events.size,0);
  assert.equal(native.at(-1).op,'captureStop');
});
test('iOS native source is registered with the controller and linked to iOS-only runtimes',async()=>{
  const project=await readFile(new URL('../.arkui-x/ios/app.xcodeproj/project.pbxproj',import.meta.url),'utf8');
  for(const name of ['StudyHelperIOSBridge.mm','StudyHelperAudioCapture.mm','StudyHelperSpeechEngine.mm','StudyHelperWidgetReloader.swift','StudyHelperScheduleWidget.swift']) assert.ok(project.includes(name));
  assert.match(project,/productType = "com.apple.product-type.app-extension"/);
  assert.match(project,/frameworks\/sherpa-onnx\.xcframework/);
  assert.match(project,/frameworks\/onnxruntime\.xcframework/);
  assert.doesNotMatch(project,/\.so\b|JCS8W75JJS|ARCHS = arm64/);
  const bridge=await readFile(new URL('../.arkui-x/ios/app/StudyHelperIOSBridge.mm',import.meta.url),'utf8');
  for(const operation of ['pickAttachment','pickKnowledge','pickImage','removeImage','speechOpen','speechAccept','microphonePermission','captureStart','captureStop','publishWidget']) assert.ok(bridge.includes('@"'+operation+'"'));
  const loader=await source('IOSLocalSpeech.js');
  assert.doesNotMatch(loader,/Android|Harmony|lib.*\.so/);
});


function parseProject(text) {
  const tokens=(text.match(/"(?:\\.|[^"\\])*"|\/\*[\s\S]*?\*\/|\/\/[^\n]*|[{}();=,]|[^\s{}();=,]+/g)||[])
    .filter(value=>!value.startsWith('/*')&&!value.startsWith('//'));
  let index=0;
  const read=()=>{
    const token=tokens[index++];
    if(token==='{') {
      const result={};
      while(tokens[index]!=='}') {
        assert.ok(index<tokens.length,'unterminated dictionary');
        const key=read();assert.equal(tokens[index++],'=');
        assert.ok(!Object.hasOwn(result,key),'duplicate key '+key);
        result[key]=read();assert.equal(tokens[index++],';');
      }
      index++;return result;
    }
    if(token==='(') {
      const result=[];
      while(tokens[index]!==')') {
        assert.ok(index<tokens.length,'unterminated array');
        result.push(read());
        if(tokens[index]!==')')assert.equal(tokens[index++],',');
      }
      index++;return result;
    }
    assert.ok(token!==undefined,'unexpected end of project');
    return token.startsWith('"')?JSON.parse(token):token;
  };
  const project=read();assert.equal(index,tokens.length);return project;
}
test('Xcode project graph links the widget dependency, extension embedding and native source build phases',async()=>{
  const text=await readFile(new URL('../.arkui-x/ios/app.xcodeproj/project.pbxproj',import.meta.url),'utf8');
  const project=parseProject(text),objects=project.objects;
  const root=objects[project.rootObject];assert.equal(root.isa,'PBXProject');
  const targets=root.targets.map(id=>objects[id]);
  const app=targets.find(target=>target.name==='app'),widget=targets.find(target=>target.name==='ScheduleWidget');
  assert.ok(app&&widget);
  const widgetID=root.targets.find(id=>objects[id]===widget);
  assert.ok(app.dependencies.some(id=>objects[id].target===widgetID));
  const phases=app.buildPhases.map(id=>objects[id]);
  const copied=phases.filter(phase=>phase.isa==='PBXCopyFilesBuildPhase').flatMap(phase=>phase.files).map(id=>objects[objects[id].fileRef]);
  assert.ok(copied.some(file=>file.path==='ScheduleWidget.appex'));
  const compiled=phases.filter(phase=>phase.isa==='PBXSourcesBuildPhase').flatMap(phase=>phase.files).map(id=>objects[objects[id].fileRef].path);
  for(const file of ['StudyHelperIOSBridge.mm','StudyHelperAudioCapture.mm','StudyHelperSpeechEngine.mm','StudyHelperWidgetReloader.swift']) assert.ok(compiled.includes(file),file);
  for(const target of [app,widget])for(const id of objects[target.buildConfigurationList].buildConfigurations){
    const settings=objects[id].buildSettings;
    assert.equal(settings.STUDYHELPER_APP_GROUP,'group.com.hdukk.studyhelper');
    assert.equal(settings.IPHONEOS_DEPLOYMENT_TARGET,'15.0');
    assert.ok(settings.CODE_SIGN_ENTITLEMENTS);
  }

  function walk(value){
    if(typeof value==='string'&&/^[A-F0-9]{24}$/.test(value))assert.ok(objects[value],'missing object '+value);
    else if(Array.isArray(value))value.forEach(walk);
    else if(value&&typeof value==='object')Object.values(value).forEach(walk);
  }
  walk(project);
});

test('iOS icon build phase reuses shared layers and declares every generated PNG before resources compile',async()=>{
  const project=parseProject(await readFile(new URL('../.arkui-x/ios/app.xcodeproj/project.pbxproj',import.meta.url),'utf8'));
  const objects=project.objects,root=objects[project.rootObject];
  const app=root.targets.map(id=>objects[id]).find(target=>target.name==='app');
  const phases=app.buildPhases.map(id=>objects[id]);
  const index=phases.findIndex(phase=>phase.name==='Prepare shared app icons');
  assert.ok(index>=0&&index<phases.findIndex(phase=>phase.isa==='PBXResourcesBuildPhase'));
  const phase=phases[index];
  assert.match(phase.shellScript,/render-ios-app-icons\.swift/);
  assert.doesNotMatch(phase.shellScript,/curl|wget|git clone|codesign|xcodebuild/);
  for(const layer of ['foreground.png','background.png'])assert.ok(phase.inputPaths.some(path=>path.endsWith(layer)));
  const manifest=JSON.parse(await readFile(new URL('../.arkui-x/ios/app/Assets.xcassets/AppIcon.appiconset/Contents.json',import.meta.url),'utf8'));
  const filenames=manifest.images.map(image=>image.filename);
  assert.equal(new Set(filenames).size,filenames.length);
  for(const image of manifest.images){
    assert.ok(image.filename?.endsWith('.png'));
    assert.ok(phase.outputPaths.some(path=>path.endsWith('/'+image.filename)),image.filename);
    const pixels=Number(image.size.split('x')[0])*Number(image.scale.replace('x',''));
    assert.ok(Number.isInteger(pixels)&&pixels>0);
  }
});
