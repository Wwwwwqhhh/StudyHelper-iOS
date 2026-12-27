import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { stripTypeScriptTypes } from 'node:module';

const controllerSource=(await readFile(new URL('../entry/src/main/ets/services/VoiceChatController.ets',import.meta.url),'utf8')).replace(/^import[^\n]*\n/gm,'');
const streamingSource=(await readFile(new URL('../entry/src/main/ets/services/StreamingSpeechUtterance.ets',import.meta.url),'utf8')).replace(/^import[^\n]*\n/gm,'');
const inputLevelSource=await readFile(new URL('../entry/src/main/ets/services/SpeechInputLevel.ets',import.meta.url),'utf8');
const speechOutputSource=await readFile(new URL('../entry/src/main/ets/services/TextToSpeechService.ets',import.meta.url),'utf8');
const compiled=stripTypeScriptTypes(`export function create(deps){
 const {nativeSpeechDependencies,NativeSpeechCapture,TextToSpeechService}=deps;
 const setTimeout=deps.timers?.set??globalThis.setTimeout;const clearTimeout=deps.timers?.clear??globalThis.clearTimeout;
 const currentPlatform=()=> deps.platform||'harmony';const readDefaultSpeechMode=async()=> deps.mode||'system';
 const speechConfigStore={initialize:async()=>{await deps.configReady;},getEffectiveConfig:()=>({url:'https://test.invalid',model:'test',credentialId:'test'}),resolveKey:async()=> 'test'};const speechWav=pieces=>pieces;
 const readSpeechHotwords=async()=>[];const activeSpeechHotwords=()=>[];
 const SPEECH_MAX_PCM_BYTES=960000;const speechReplyText=text=>text;
 ${speechOutputSource.match(/const VOICE_CHAT_RATE: number = [\d.]+;/)[0]}
 ${inputLevelSource.replaceAll('export ', '')}
 ${streamingSource.replace('export class','class').replaceAll('export interface','interface')}
 ${controllerSource.replace('export class','class').replaceAll('export interface','interface')}
 return VoiceChatController;
}`,{mode:'transform'});
const {create}=await import('data:text/javascript;base64,'+Buffer.from(compiled).toString('base64'));
const tick=()=>new Promise(resolve=>setImmediate(resolve));
function fixture(mode='system',holdStop=false,configReady=undefined,options={}){
 const views=[],sent=[],spoken=[],cloudAudio=[],levels=[];let capture, stopped=0, calls=0, cloudCalls=0, localOpens=0, completePlay, stopRelease, captureStarts=0,nativeCaptureStarts=0,iosCaptureStarts=0;
 class Capture {async start(callback){captureStarts++;nativeCaptureStarts++;capture=callback;}async stop(){capture=undefined;await options.captureRelease;}}
 class IOSCapture {drainsOnStop=true;async start(callback){captureStarts++;iosCaptureStarts++;capture=callback;await options.captureReady;}async stop(){capture=undefined;await options.captureRelease;}}
 class Output {async speak(text){spoken.push(text);return new Promise(resolve=>completePlay=resolve);}async stop(){stopped++;completePlay?.({status:'cancelled'});if(holdStop&&stopped===1)await new Promise(resolve=>stopRelease=resolve);}async dispose(){await this.stop();}}
 const deps={mode,platform:options.platform,configReady,timers:options.timers,nativeSpeechDependencies:()=>({permission:async()=>options.permission!==false,capture:()=>new IOSCapture(),system:async()=>{
  localOpens++;if(mode==='cloud')throw new Error('本地模型未下载');
  let event,blocks=0;return {requiresPcm:true,start:async(_id,callback)=>{event=callback;await options.localReady;},cancel(){},write(){},writeBuffered:async()=>{blocks++;event({state:'partial',text:options.constantPartial??('实时文字'+blocks)});},finish:async()=>{if(options.holdFinal)await new Promise(()=>{});event({state:'result',text:'说话'+(++calls)});}};
 },cloud:{cancel(){},transcribe:async(_config,_key,audio)=>{cloudAudio.push(audio);return '云端最终'+(++cloudCalls);}}}),NativeSpeechCapture:Capture,TextToSpeechService:options.output??Output};
 const Controller=create(deps);let nextId=2;
 const controller=new Controller(view=>views.push(view),async(text,accepted)=>{sent.push(text);accepted(nextId);nextId+=2;},level=>levels.push(level));
 const frames=(amplitude,count)=>{for(let i=0;i<count;i++){const data=new Int16Array(320);for(let j=0;j<data.length;j++)data[j]=(j%2?amplitude:-amplitude);capture?.(data.buffer);}};
 const say=async()=>{frames(1800,24);frames(0,78);await tick();await tick();};
 return {controller,views,sent,spoken,cloudAudio,levels,frames,say,get capture(){return capture;},get stopped(){return stopped;},get captureStarts(){return captureStarts;},get nativeCaptureStarts(){return nativeCaptureStarts;},get iosCaptureStarts(){return iosCaptureStarts;},releaseStop:()=>stopRelease?.(),get localOpens(){return localOpens;},get cloudCalls(){return cloudCalls;},finishPlay:(result={status:'completed'})=>completePlay?.(result)};
}
test('local speech closes input before sending, then restores it after the reply',async t=>{
 const f=fixture();t.after(()=>f.controller.stop());
 f.controller.update(true,[]);await f.controller.start({},[]);
 f.frames(1800,6);assert.ok(f.views.some(v=>v.previewLabel==='正在识别'&&v.preview));
 f.frames(1800,18);f.frames(0,44);assert.ok(f.capture);
 f.frames(0,1);assert.equal(f.capture,undefined);assert.equal(f.levels.at(-1),-1);
 await tick();await tick();assert.deepEqual(f.sent,['说话1']);
 f.controller.update(false,[]);await f.say();assert.deepEqual(f.sent,['说话1']);
 assert.equal(f.views.at(-1).status,'正在思考…');
 f.controller.update(true,[{id:3,role:'assistant',text:'回答'}]);await tick();
 assert.deepEqual(f.spoken,['回答']);assert.equal(f.capture,undefined);
 f.finishPlay();await tick();assert.equal(f.captureStarts,2);
 await f.say();assert.deepEqual(f.sent,['说话1','说话2']);
});
for (const mode of ['system', 'cloud']) {
test(`${mode} recognition uses local narration and keeps the microphone closed during synthesis`,async t=>{
 const read=async name=>(await readFile(new URL('../entry/src/main/ets/services/'+name+'.ets',import.meta.url),'utf8')).replace(/^import\b[\s\S]*?;\r?\n/gm,'');
 const service=(await read('TextToSpeechService')).replace("await import('./LocalNarrationOutput')","{LocalNarrationOutput}");
 const local=(await read('LocalNarrationOutput')).replace(/async function loadNarrationBackend[\s\S]*?(?=export function applyNarrationGain)/,
   'async function loadNarrationBackend() { return native; }\n');
 const source=stripTypeScriptTypes(`export function create(native,fs){
   const localNarrationModelStore={requireReady:async()=>'/device/model'};
   ${local.replaceAll('export ','')}
   ${service.replaceAll('export ','')}
   return TextToSpeechService;
 }`,{mode:'transform'});
 const api=await import('data:text/javascript;base64,'+Buffer.from(source).toString('base64'));
 const requests=[],played=[],rates=[],removed=[];
 let respond,finish;
 const native={
   synthesize(directory,text,_path,rate){
     assert.equal(directory,'/device/model');
     requests.push(text);rates.push(rate);
     return new Promise((resolve,reject)=>respond={resolve,reject});
   },
   play:async path=>{played.push(path);return new Promise(resolve=>finish=resolve);},
   stop:async()=>finish?.('cancelled')
 };
 const quietWav=Buffer.alloc(48);
 quietWav.write('RIFF',0);quietWav.writeUInt32LE(40,4);quietWav.write('WAVEfmt ',8);
 quietWav.writeUInt32LE(16,16);quietWav.writeUInt16LE(1,20);quietWav.writeUInt16LE(1,22);
 quietWav.writeUInt32LE(44100,24);quietWav.writeUInt32LE(88200,28);
 quietWav.writeUInt16LE(2,32);quietWav.writeUInt16LE(16,34);quietWav.write('data',36);
 quietWav.writeUInt32LE(4,40);quietWav.writeInt16LE(1000,44);quietWav.writeInt16LE(-1000,46);
 const written=[];
 const fs={OpenMode:{READ_ONLY:1,WRITE_ONLY:2,TRUNC:4},stat:async()=>({size:quietWav.length}),
   open:async()=>({fd:1}),close:async()=>{},
   read:async(_fd,bytes)=>{new Uint8Array(bytes).set(quietWav);return quietWav.length;},
   write:async(_fd,bytes)=>{written.push(Buffer.from(bytes).readInt16LE(44));return bytes.byteLength;},
   unlink:async path=>{removed.push(path);}
 };
 const f=fixture(mode,false,undefined,{output:api.create(native,fs)});
 t.after(()=>f.controller.stop());
 f.controller.update(true,[]);await f.controller.start({cacheDir:'/cache'},[]);
 await f.say();await f.say();
 const reply={id:3,role:'assistant',text:'第一条回答。再说一句！'};
 f.controller.update(true,[reply]);f.controller.update(true,[reply]);await tick();
 assert.deepEqual(requests,[reply.text]);assert.deepEqual(rates,[1.25]);
 assert.deepEqual(f.sent,[mode==='system'?'说话1':'云端最终1']);
 assert.equal(f.capture,undefined);
 respond.resolve();await tick();
 assert.equal(played.length,1);assert.deepEqual(written,[3000]);assert.equal(f.capture,undefined);
 finish('completed');await tick();assert.equal(f.captureStarts,2);assert.deepEqual(removed,played);
 await f.say();f.controller.update(true,[reply,{id:5,role:'assistant',text:'第二条回答'}]);await tick();
 assert.deepEqual(requests,[reply.text,'第二条回答']);
 respond.reject(new Error('本地合成失败'));await tick();
 assert.match(f.views.at(-1).status,/朗读失败.*本地合成失败/);assert.equal(played.length,1);assert.equal(f.captureStarts,3);
});
}
test('cloud transcription closes input before the network response and cannot accept a supplement',async t=>{
 const f=fixture('cloud');t.after(()=>f.controller.stop());
 f.controller.update(true,[]);await f.controller.start({},[]);
 let resolve;
 f.controller.dependencies.cloud.transcribe=async()=>new Promise(done=>resolve=done);
 const old=f.capture;await f.say();
 assert.equal(f.capture,undefined);assert.equal(f.levels.at(-1),-1);
 old(new Int16Array(16000).fill(1800).buffer);
 assert.deepEqual(f.sent,[]);assert.equal(f.levels.at(-1),-1);
 resolve('问题');await tick();assert.deepEqual(f.sent,['问题']);
 f.controller.update(false,[]);await f.say();assert.equal(f.capture,undefined);
 f.controller.update(true,[{id:3,role:'error',text:'请求失败'}]);await tick();
 assert.equal(f.captureStarts,2);assert.ok(f.capture);assert.deepEqual(f.spoken,[]);
});
test('a brief noise does not close the microphone or start an empty turn',async t=>{
 const f=fixture('cloud');t.after(()=>f.controller.stop());
 f.controller.update(true,[]);await f.controller.start({},[]);
 f.frames(1800,2);f.frames(0,78);await tick();
 assert.ok(f.capture);assert.deepEqual(f.sent,[]);assert.equal(f.cloudCalls,0);
});
test('a late reply after an exit cannot reopen capture or play',async()=>{
 const f=fixture('cloud');f.controller.update(true,[]);await f.controller.start({},[]);
 await f.say();f.controller.stop();
 f.controller.update(true,[{id:3,role:'assistant',text:'回答'}]);await tick();
 assert.deepEqual(f.spoken,[]);assert.equal(f.capture,undefined);assert.equal(f.captureStarts,1);
});
test('a failed narration stays visible while the microphone continues to receive input',async()=>{
 const f=fixture('cloud');f.controller.update(true,[]);await f.controller.start({},[]);
 await f.say();f.controller.update(true,[{id:3,role:'assistant',text:'回答'}]);await tick();
 f.finishPlay({status:'failed',message:'HTTP 404'});await tick();
 assert.match(f.views.at(-1).status,/朗读失败.*404/);
 f.frames(1800,10);assert.ok(f.capture);assert.equal(f.views.at(-1).status,'正在聆听…');
 f.controller.stop();
});
test('when thinking is suspended, returning to the same page waits for the outstanding reply',async t=>{
 const f=fixture('cloud');t.after(()=>f.controller.stop());
 f.controller.update(true,[]);await f.controller.start({},[]);await f.say();
 f.controller.update(false,[]);f.controller.suspend();f.controller.resume();await tick();
 assert.equal(f.capture,undefined);assert.equal(f.captureStarts,1);
 f.controller.update(true,[{id:3,role:'assistant',text:'后台回答'}]);await tick();
 assert.deepEqual(f.spoken,[]);assert.equal(f.captureStarts,2);
});
test('late PCM cannot enter the old or reopened microphone and exit never reopens it',async()=>{
 const f=fixture('cloud');f.controller.update(true,[]);await f.controller.start({},[]);
 const old=f.capture;await f.say();
 f.controller.update(true,[{id:3,role:'assistant',text:'回答'}]);await tick();
 const noise=new Int16Array(16000).fill(2000).buffer;
 old(noise);assert.equal(f.levels.at(-1),-1);
 f.finishPlay();await tick();assert.equal(f.captureStarts,2);
 old(noise);assert.equal(f.levels.at(-1),-1);
 await f.say();assert.equal(f.cloudCalls,2);
 f.controller.update(true,[{id:5,role:'assistant',text:'第二条'}]);await tick();
 f.controller.stop();f.finishPlay();await tick();
 assert.equal(f.captureStarts,2);assert.equal(f.capture,undefined);
});
test('playback waits for physical microphone shutdown, then restores capture after a player error',async()=>{
 let release;
 const captureRelease=new Promise(resolve=>release=resolve);
 const f=fixture('cloud',false,undefined,{captureRelease});
 f.controller.update(true,[]);await f.controller.start({},[]);await f.say();
 f.controller.update(true,[{id:3,role:'assistant',text:'回答'}]);await tick();
 assert.deepEqual(f.spoken,[]);assert.equal(f.capture,undefined);
 release();await tick();assert.deepEqual(f.spoken,['回答']);
 f.finishPlay({status:'failed',message:'播放失败'});await tick();
 assert.equal(f.captureStarts,2);await f.say();assert.equal(f.cloudCalls,2);f.controller.stop();
});
test('unrelated text replies never trigger TTS and explicit exit cancels waiting speech',async()=>{
 const f=fixture();f.controller.update(true,[{id:1,role:'assistant',text:'普通文字'}]);await f.controller.start({},[]);
 f.controller.update(true,[{id:1,role:'assistant',text:'普通文字'}]);assert.deepEqual(f.spoken,[]);
 await f.say();f.controller.update(false,[]);await f.say();f.controller.stop();
 f.controller.update(true,[{id:3,role:'assistant',text:'退出后到达'}]);await tick();assert.deepEqual(f.sent,['说话1']);assert.deepEqual(f.spoken,[]);assert.equal(f.controller.active(),false);
});

test('suspending and returning to the same voice conversation does not replay a background reply',async()=>{
 const f=fixture();f.controller.update(true,[]);await f.controller.start({},[]);await f.say();
 f.controller.suspend();f.controller.update(true,[{id:3,role:'assistant',text:'后台回答'}]);f.controller.resume();await tick();await tick();
 assert.equal(f.controller.active(),true);assert.deepEqual(f.spoken,[]);await f.say();f.controller.update(true,[{id:5,role:'assistant',text:'当前回答'}]);await tick();assert.deepEqual(f.spoken,['当前回答']);f.controller.stop();
});

test('local voice bubbles update from ASR partial results before silence or submit',async()=>{
 const f=fixture();f.controller.update(true,[]);await f.controller.start({},[]);
 f.frames(1800,12);await tick();assert.ok(f.views.at(-1).preview.startsWith('实时文字'));const first=f.views.at(-1).preview;
 f.frames(1800,12);await tick();assert.notEqual(f.views.at(-1).preview,first);assert.equal(f.sent.length,0);
 f.frames(0,78);await tick();await tick();assert.deepEqual(f.sent,['说话1']);f.controller.stop();
});
test('cloud voice chat works without a local model and transcribes only after speech ends',async()=>{
 const f=fixture('cloud');f.controller.update(true,[]);await f.controller.start({},[]);
 assert.equal(f.controller.active(),true);assert.equal(f.localOpens,0);
 f.frames(1800,24);await tick();assert.equal(f.views.at(-1).preview,'听到你说话了…');assert.equal(f.views.at(-1).previewLabel,'正在聆听');assert.equal(f.cloudCalls,0);assert.equal(f.sent.length,0);
 f.frames(0,78);await tick();await tick();assert.deepEqual(f.sent,['云端最终1']);
 f.controller.update(false,[]);await f.say();assert.equal(f.localOpens,0);assert.equal(f.cloudCalls,1);assert.deepEqual(f.sent,['云端最终1']);
 f.controller.update(true,[{id:3,role:'assistant',text:'普通云端回复'}]);await tick();assert.deepEqual(f.sent,['云端最终1']);assert.deepEqual(f.spoken,['普通云端回复']);f.controller.stop();
});

test('cloud voice levels start from PCM during setup and reset on suspend and stop',async()=>{
 let ready;
 const f=fixture('cloud',false,new Promise(resolve=>ready=resolve));
 const starting=f.controller.start({},[]);await tick();
 assert.deepEqual(f.levels,[]);
 f.frames(0,1);f.frames(4000,3);assert.equal(f.levels[0],0);assert.ok(f.levels.at(-1)>0);
 ready();await starting;
 f.controller.update(false,[]);f.frames(4000,3);assert.ok(f.levels.at(-1)>0);
 f.controller.suspend();assert.equal(f.levels.at(-1),-1);
 f.frames(4000,3);assert.equal(f.levels.at(-1),-1);
 f.controller.resume();await tick();f.frames(0,1);assert.equal(f.levels.at(-1),0);
 f.controller.stop();assert.equal(f.levels.at(-1),-1);
});

test('resume waits for old audio playback cleanup before a new microphone capture begins',async()=>{
 const f=fixture('system',true);f.controller.update(true,[]);await f.controller.start({},[]);await f.say();
 f.controller.update(true,[{id:3,role:'assistant',text:'正在播放'}]);await tick();assert.deepEqual(f.spoken,['正在播放']);
 f.controller.suspend();f.controller.update(true,[]);f.controller.resume();await tick();assert.equal(f.captureStarts,1);
 f.releaseStop();await tick();await tick();assert.equal(f.captureStarts,2);f.controller.stop();
});

test('short noise spikes do not restart the pause, but continued speech does',async t=>{
 const f=fixture('cloud');t.after(()=>f.controller.stop());
 f.controller.update(true,[]);await f.controller.start({},[]);
 f.frames(1800,24);f.frames(0,35);f.frames(1800,10);f.frames(0,35);
 assert.equal(f.cloudCalls,0);
 f.frames(1800,2);f.frames(0,10);await tick();
 assert.equal(f.cloudCalls,1);assert.deepEqual(f.sent,['云端最终1']);
});
test('steady background noise after a voice no longer holds cloud transcription open',async()=>{
 const f=fixture('cloud');f.controller.update(true,[]);await f.controller.start({},[]);
 f.frames(1800,24);f.frames(620,68);await tick();assert.deepEqual(f.sent,['云端最终1']);
 f.frames(620,250);await tick();assert.equal(f.cloudCalls,1);assert.equal(f.controller.active(),true);f.controller.stop();
});
test('cloud voice with no detected pause is handed off at the bounded segment length',async()=>{
 const f=fixture('cloud');f.controller.update(true,[]);await f.controller.start({},[]);
 f.frames(0,25);f.frames(1800,1999);await tick();assert.equal(f.cloudCalls,0);
 f.frames(1800,1);await tick();assert.equal(f.cloudCalls,2);assert.equal(f.controller.active(),true);
 assert.deepEqual(f.sent,['云端最终1 云端最终2']);
 assert.deepEqual(f.cloudAudio.map(parts=>parts.reduce((total,part)=>total+part.byteLength,0)),[960000,336000]);
 f.controller.stop();
});
test('local recognition joins the two internal segments of a 40-second turn',async t=>{
 const f=fixture('system');t.after(()=>f.controller.stop());
 f.controller.update(true,[]);await f.controller.start({},[]);
 f.frames(1800,1999);await tick();assert.deepEqual(f.sent,[]);
 f.frames(1800,1);await tick();await tick();
 assert.deepEqual(f.sent,['说话1 说话2']);
});
test('failed recognition and rejected messages reopen the microphone without retrying the old input',async t=>{
 const f=fixture('cloud');t.after(()=>f.controller.stop());
 f.controller.update(true,[]);await f.controller.start({},[]);
 f.controller.dependencies.cloud.transcribe=async()=>{throw Error('识别失败');};
 await f.say();assert.equal(f.captureStarts,2);assert.deepEqual(f.sent,[]);
 f.controller.dependencies.cloud.transcribe=async()=>'新问题';
 f.controller.send=async()=>{};
 await f.say();assert.equal(f.captureStarts,3);
 assert.match(f.views.at(-1).status,/消息未提交/);assert.equal(f.controller.pending,'');
});
test('a steady background level cannot trigger consecutive 40-second turns or stop narration',async()=>{
 const f=fixture('cloud');f.controller.update(true,[]);await f.controller.start({},[]);
 f.frames(1800,2000);await tick();
 f.controller.update(true,[{id:3,role:'assistant',text:'回答'}]);await tick();
 f.frames(1800,2000);await tick();
 assert.equal(f.cloudCalls,2);
 assert.deepEqual(f.spoken,['回答']);assert.equal(f.stopped,0);
 f.frames(5000,24);f.frames(1800,80);await tick();
 assert.equal(f.stopped,0);assert.equal(f.cloudCalls,2);
 f.finishPlay();await tick();f.frames(5000,24);f.frames(1800,100);await tick();
 assert.equal(f.cloudCalls,3);
 f.controller.stop();
});
test('speech recorded while cloud configuration is still loading keeps the first words',async()=>{
 let release;const configReady=new Promise(resolve=>release=resolve);
 const f=fixture('cloud',false,configReady);f.controller.update(true,[]);const startup=f.controller.start({},[]);await tick();
 assert.equal(f.captureStarts,1);f.frames(1600,10);f.frames(2100,14);f.frames(0,78);await tick();
 assert.equal(f.cloudCalls,0);assert.match(f.views.at(-1).status,/已开始收音/);
 release();await startup;await tick();assert.deepEqual(f.sent,['云端最终1']);
 assert.equal(new Int16Array(f.cloudAudio[0][0])[1],1600);f.controller.stop();
});

test('voice chat never shows listening until the microphone delivers its first frame',async()=>{
 const f=fixture('cloud');f.controller.update(true,[]);await f.controller.start({},[]);
 assert.ok(f.views.length>0);assert.ok(f.views.every(view=>view.status!=='正在聆听…'));
 assert.equal(f.views.at(-1).status,'正在开启麦克风…');
 f.frames(0,1);assert.equal(f.views.at(-1).status,'正在聆听…');assert.equal(f.views.at(-1).preview,'正在聆听…');f.controller.stop();
});

function timerClock(){
 let time=0,id=0;const scheduled=new Map();
 return {set(fn,delay){const key=++id;scheduled.set(key,{fn,at:time+delay});return key;},clear(key){scheduled.delete(key);},
  advance(ms){const end=time+ms;for(;;){const next=[...scheduled.entries()].filter(([,item])=>item.at<=end).sort((a,b)=>a[1].at-b[1].at)[0];if(!next)break;scheduled.delete(next[0]);time=next[1].at;next[1].fn();}time=end;}};
}
test('unchanged local text does not truncate ongoing speech, and stalled input can still end the turn',async()=>{
 const timers=timerClock();const f=fixture('system',false,undefined,{timers,constantPartial:'有识别结果'});
 f.controller.update(true,[]);await f.controller.start({},[]);f.frames(1800,24);await tick();assert.equal(f.views.at(-1).preview,'有识别结果');
 timers.advance(2000);f.frames(1800,60);await tick();assert.equal(f.sent.length,0);
 timers.advance(501);await tick();assert.deepEqual(f.sent,[]);
 timers.advance(2500);await tick();await tick();assert.deepEqual(f.sent,['说话1']);f.controller.stop();
});
test('cloud endpoint deadline still fires when the device stops delivering PCM',async()=>{
 const timers=timerClock();const f=fixture('cloud',false,undefined,{timers});f.controller.update(true,[]);await f.controller.start({},[]);
 f.frames(1800,24);timers.advance(39999);await tick();assert.equal(f.cloudCalls,0);
 timers.advance(1);await tick();assert.deepEqual(f.sent,['云端最终1']);f.controller.stop();
});
test('a stalled local final response reports an error without automatically submitting partial words',async()=>{
 const timers=timerClock();const f=fixture('system',false,undefined,{timers,holdFinal:true});f.controller.update(true,[]);await f.controller.start({},[]);
 await f.say();timers.advance(8000);await tick();assert.match(f.views.at(-1).status,/未返回最终文字/);assert.deepEqual(f.sent,[]);f.controller.stop();
});
test('pending voice text identifies a confirmation block and waits until chat is ready',async()=>{
 const f=fixture('cloud');f.controller.update(false,[],'请先处理待确认操作');await f.controller.start({},[]);
 await f.say();assert.equal(f.views.at(-1).previewLabel,'请先处理待确认操作');assert.equal(f.sent.length,0);
 f.controller.update(true,[]);await tick();assert.deepEqual(f.sent,['云端最终1']);f.controller.stop();
});

test('batched microphone data preserves speech and silence boundaries', async () => {
 const f = fixture('cloud');
 await f.controller.start({}, []);
 const packet = new Int16Array(24000);
 packet.fill(4000, 0, 6400);
 f.capture(packet.buffer);
 await tick();
 assert.ok(f.levels.length > 10);
 assert.ok(f.levels.includes(0));
 assert.equal(f.levels.at(-1), -1);
 assert.equal(f.cloudCalls, 1);
 f.controller.stop();
});

test('local microphone levels move before the recognizer is ready or produces text', async () => {
 let ready;
 const f = fixture('system', false, undefined, {localReady: new Promise(resolve => ready = resolve)});
 const starting = f.controller.start({}, []);
 await tick();
 f.frames(0, 1);
 f.frames(4000, 12);
 assert.equal(f.levels[0], 0);
 assert.ok(f.levels.at(-1) > 0);
 assert.deepEqual(f.sent, []);
 assert.equal(f.localOpens, 1);
 f.controller.stop();
 ready();
 await starting;
});

test('exiting during playback releases speech output once', async () => {
 const f = fixture('cloud');
 await f.controller.start({}, []);
 await f.say();
 f.controller.update(true, [{id:3, role:'assistant', text:'回答'}]);
 await tick();
 assert.equal(f.spoken.length, 1);
 f.controller.stop();
 await tick();
 assert.equal(f.stopped, 1);
 assert.equal(f.capture, undefined);
});

for(const platform of ['ios','android','harmony'])for(const mode of ['system','cloud']){
 test(`${platform} ${mode} continuous voice uses its original platform capture and resumes after local narration`,async t=>{
  const f=fixture(mode,false,undefined,{platform});t.after(()=>f.controller.stop());
  f.controller.update(true,[]);await f.controller.start({},[]);await f.say();
  assert.deepEqual(f.sent,[mode==='system'?'说话1':'云端最终1']);assert.equal(f.capture,undefined);
  assert.equal(f.iosCaptureStarts,platform==='ios'?1:0);assert.equal(f.nativeCaptureStarts,platform==='ios'?0:1);
  f.controller.update(true,[{id:3,role:'assistant',text:'第一轮回复'}]);await tick();assert.deepEqual(f.spoken,['第一轮回复']);assert.equal(f.capture,undefined);
  f.finishPlay();await tick();await tick();assert.equal(f.captureStarts,2);
  await f.say();assert.deepEqual(f.sent,mode==='system'?['说话1','说话2']:['云端最终1','云端最终2']);
 });
}

test('iOS microphone denial never creates a capture and preserves the permission error',async t=>{
 const f=fixture('system',false,undefined,{platform:'ios',permission:false});t.after(()=>f.controller.stop());await f.controller.start({},[]);
 assert.equal(f.captureStarts,0);assert.deepEqual(f.sent,[]);assert.match(f.views.at(-1).status,/麦克风权限/);
});

test('iOS stop while native capture starts ignores late PCM and cannot send a stale turn',async()=>{
 let release;const f=fixture('cloud',false,undefined,{platform:'ios',captureReady:new Promise(resolve=>release=resolve)});
 f.controller.update(true,[]);const starting=f.controller.start({},[]);await tick();const late=f.capture;f.controller.stop();release();await starting;
 late?.(new Int16Array(6400).fill(1800).buffer);await tick();assert.deepEqual(f.sent,[]);assert.equal(f.controller.active(),false);
});

test('iOS suspend releases the microphone and resume starts a fresh capture',async t=>{
 const f=fixture('cloud',false,undefined,{platform:'ios'});t.after(()=>f.controller.stop());await f.controller.start({},[]);f.controller.suspend();await tick();assert.equal(f.capture,undefined);
 f.controller.resume();await tick();await tick();assert.equal(f.iosCaptureStarts,2);assert.equal(f.nativeCaptureStarts,0);
});
