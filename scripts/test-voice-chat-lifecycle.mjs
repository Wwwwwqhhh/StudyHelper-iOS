import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { stripTypeScriptTypes } from 'node:module';

const read = async path => (await readFile(new URL('../entry/src/main/ets/'+path,import.meta.url),'utf8')).replace(/\r\n/g,'\n');
const importSource = async text => import('data:text/javascript;base64,'+Buffer.from(stripTypeScriptTypes(text,{mode:'transform'})).toString('base64'));
const lifecycleSource=await read('services/SpeechLifecycle.ets');
const screenSource=await read('screens/ChatScreen.ets');
const screenMethods=screenSource.slice(screenSource.indexOf('  aboutToAppear(): void'),screenSource.indexOf('  @BuilderParam homeworkContent:'));
const {create}=await importSource(`export function create(deps){
 ${lifecycleSource.replace(/export function/g,'function')}
 const {VoiceChatController}=deps;
 const getAIStorageContext=c=>c;const currentPlatform=()=> 'harmony';const Edge={Bottom:'bottom'};
 class ScreenHost {
  constructor(){Object.assign(this,{meter:{push(){}},active:true,readOnly:false,conversationId:'first',messages:[],pendingTask:false,busy:false,thinking:false,voiceOwner:'',voiceAlive:false,voiceRevision:0,voiceNotice:'',voiceNoticeTimer:-1,voiceScrollTimer:-1,voiceView:{active:false,status:'',preview:'',previewLabel:''},courseTitles:[],chatScroller:{scrollEdge(){}},inputController:{stopEditing(){}},isVoicePageVisible:()=>true,getUIContext:()=>({getHostContext:()=>({})}),onVoiceSend:async()=>{deps.sends++}});}
  ${screenMethods}
 }
 return {screen:new ScreenHost(),prepareActiveSpeech,suspendActiveVoiceChat,resumeActiveVoiceChat,endActiveVoiceChat,pauseVisibleVoiceChat,setNativeVoiceForeground,registerSpeechPreparation,cancelActiveSpeech};
}`);
function fixture(){
 const calls=[];const deps={sends:0,VoiceChatController:class {
  constructor(report,send){this.report=report;this.send=send;this.enabled=false;this.paused=false;}
  active(){return this.enabled;}
  ownsModel(){return this.enabled&&!this.paused;}
  async start(){this.enabled=true;this.paused=false;calls.push('start');this.report({active:true,preview:'',previewLabel:'',status:'listening'});}
  suspend(){if(this.enabled&&!this.paused){this.paused=true;calls.push('pause');this.report({active:true,preview:'',previewLabel:'',status:'paused'});}}
  resume(){if(this.enabled&&this.paused){this.paused=false;calls.push('resume');this.report({active:true,preview:'',previewLabel:'',status:'listening'});}}
  update(allowed,messages){calls.push(['update',allowed,messages.length]);}
  stop(){if(this.enabled)calls.push('stop');this.enabled=false;this.paused=false;this.report({active:false,preview:'',previewLabel:'',status:''});}
 }};
 const env=create(deps);env.screen.aboutToAppear();return {...env,calls,deps};
}
test('voice mode is suspended when settings or another tab is visible and resumes only on the original visible foreground page',async()=>{
 const f=fixture(),s=f.screen;s.toggleVoice();assert.equal(s.voice.active(),true);
 s.active=false;s.voicePageChanged();assert.equal(s.voice.paused,true);
 f.suspendActiveVoiceChat();s.active=true;s.voicePageChanged();f.prepareActiveSpeech();assert.equal(s.voice.paused,true);
 f.setNativeVoiceForeground(false);f.resumeActiveVoiceChat();assert.equal(s.voice.paused,true);
 f.setNativeVoiceForeground(true);assert.equal(s.voice.paused,false);
 // Direct parent visibility also blocks stale child props before ArkUI updates them.
 s.isVoicePageVisible=()=>false;f.pauseVisibleVoiceChat();s.voiceUpdated();assert.equal(s.voice.paused,true);
 await s.voice.send('stale',()=>{});assert.equal(f.deps.sends,0);
 s.isVoicePageVisible=()=>true;s.voicePageChanged();assert.equal(s.voice.paused,false);
 s.toggleVoice();assert.equal(s.voice.active(),false);s.active=false;s.voicePageChanged();s.active=true;s.voicePageChanged();f.suspendActiveVoiceChat();f.resumeActiveVoiceChat();assert.equal(s.voice.active(),false);s.aboutToDisappear();
});
test('history switching and read-only states do not migrate voice input or play old replies in another conversation',async()=>{
 const f=fixture(),s=f.screen;s.toggleVoice();const voice=s.voice;
 s.conversationId='other';s.voiceConversationChanged();assert.equal(voice.paused,true);assert.equal(s.voiceView.active,false);
 f.resumeActiveVoiceChat();await voice.send('old',()=>{});assert.equal(f.deps.sends,0);
 s.conversationId='first';s.voiceConversationChanged();assert.equal(voice.paused,false);
 s.readOnly=true;s.voiceUpdated();assert.equal(voice.paused,true);
 s.readOnly=false;s.voiceUpdated();assert.equal(voice.paused,false);
 f.endActiveVoiceChat();assert.equal(voice.active(),false);s.aboutToDisappear();
 // A late callback from a destroyed component cannot resurrect the UI.
 voice.report({active:true,status:'old',preview:'old',previewLabel:'old'});assert.equal(s.voiceView.active,false);
});

async function loadCloudOutput() {
 const source=(await read('services/CloudSpeechOutput.ets')).replace(/^import\b[\s\S]*?;\r?\n/gm,'')
   .replace(/await import\('\.\/(?:HarmonyVoiceOutput|AndroidVoiceChat)'\)/g,'playerModule');
 const protocol=await read('services/SpeechOutputProtocol.ets');
 return importSource(`${protocol}
 export function create(http,fs,playerModule,settings,util){
 const currentPlatform=()=>'harmony',readSpeechOutputSettings=async()=>settings;
 const resolveSpeechOutput=async()=>({...settings, request:normalizeSpeechOutputRequest(settings.request)});
 ${source.replace('export class','class')}
 return new CloudSpeechOutput({cacheDir:'/cache'});
 }`);
}

test('cloud narration sends the configured model and cancels late audio after an interruption', async () => {
 const {create}=await loadCloudOutput();
 const calls=[],files=[],played=[];
 let resolveRequest;
 const http={RequestMethod:{POST:'POST'},HttpDataType:{ARRAY_BUFFER:1},createHttp:()=>({
   request(url,options){calls.push({url,options});return new Promise(resolve=>resolveRequest=resolve);},
   destroy(){}
 })};
 const fs={OpenMode:{CREATE:1,WRITE_ONLY:2,TRUNC:4},open:async path=>{files.push(path);return {fd:1};},
   write:async(_fd,data)=>data.byteLength,close:async()=>{},unlink:async path=>{assert.equal(files.pop(),path);}};
 const playerModule={speechOutput:{play:async path=>{played.push(path);return 'completed';},stop:async()=>{}}};
 const settings={url:'https://voice.invalid/v1/audio/speech',key:'test-key',model:'test-model',voice:'alloy'};
 const output=create(http,fs,playerModule,settings);
 const response={responseCode:200,result:new Uint8Array([73,68,51,4]).buffer};
 await output.prepare();
 const first=output.speak('回答',1);
 assert.equal(calls[0].url,settings.url);
 assert.equal(calls[0].options.header.Authorization,'Bearer test-key');
 assert.deepEqual(JSON.parse(calls[0].options.extraData),{model:'test-model',input:'回答',voice:'alloy',speed:1,response_format:'mp3'});
 resolveRequest(response);assert.equal(await first,'completed');
 assert.equal(played.length,1);assert.deepEqual(files,[]);
 const second=output.speak('被打断的回答',1);
 await output.stop();resolveRequest(response);assert.equal(await second,'cancelled');
 assert.equal(played.length,1);assert.deepEqual(files,[]);
});

test('Harmony playback uses a file and completes only after the player finishes',async()=>{
 const source=(await read('services/HarmonyVoiceOutput.js')).replace(/^import[^\n]*\n/gm,'');
 const {create}=await importSource(`export function create(media,audio,fs){
 ${source.replaceAll('export ', '')}
 return speechOutput;
 }`);
 const events={}, actions=[];
 const player={on(name,callback){events[name]=callback;},async prepare(){actions.push('prepared');},
   async play(){actions.push('playing');},async release(){actions.push('released');}};
 const output=create({createAVPlayer:async()=>player},{StreamUsage:{STREAM_USAGE_VOICE_COMMUNICATION:2,STREAM_USAGE_MEDIA:1}},
   {OpenMode:{READ_ONLY:1},open:async()=>({fd:5}),close:async()=>actions.push('closed')});
 const playing=output.play('audio.mp3');
 await new Promise(resolve=>setImmediate(resolve));
 assert.equal(player.fdSrc.fd,5);
 await events.stateChange('initialized');assert.equal(player.audioRendererInfo.usage,2);await events.stateChange('prepared');
 assert.deepEqual(actions,['prepared','playing']);
 await events.stateChange('completed');
 assert.equal(await playing,'completed');
 assert.deepEqual(actions,['prepared','playing','released','closed']);
 const next=output.play('local.wav',true);await new Promise(resolve=>setImmediate(resolve));
 await events.stateChange('initialized');assert.equal(player.audioRendererInfo.usage,1);
 await output.stop();assert.equal(await next,'cancelled');
});

test('text to speech waits for an outstanding dispose before starting new playback',async()=>{
 const source=(await read('services/TextToSpeechService.ets')).replace(/^import[^\n]*\n/gm,'');
 const {TextToSpeechService}=await importSource(source);
 let releaseDispose, startedDispose;const disposed=new Promise(r=>releaseDispose=r);const disposing=new Promise(r=>startedDispose=r);const spoken=[];
 const backend={prepare:async()=>{},stop:async()=>{},dispose:async()=>{startedDispose();await disposed;},speak:async text=>{spoken.push(text);return 'completed';}};
 const service=new TextToSpeechService();service.backend=backend;service.load=async()=>backend;
 const closing=service.dispose();await disposing;
 const next=service.speak('新的回复');await new Promise(r=>setImmediate(r));assert.deepEqual(spoken,[]);
 releaseDispose();await closing;assert.equal((await next).status,'completed');assert.deepEqual(spoken,['新的回复']);
});
test('a stopped TTS request waiting for engine initialization never starts speaking',async()=>{
 const source=(await read('services/TextToSpeechService.ets')).replace(/^import[^\n]*\n/gm,'');
 const {TextToSpeechService}=await importSource(source);
 let prepareResolve, prepareStarted;const prepared=new Promise(r=>prepareResolve=r);const preparing=new Promise(r=>prepareStarted=r);const spoken=[];
 const backend={stop:async()=>{},prepare:async()=>{prepareStarted();await prepared;},speak:async text=>{spoken.push(text);return 'completed';}};
 const service=new TextToSpeechService();service.backend=backend;service.load=async()=>backend;
 const old=service.speak('旧回复');await preparing;await service.stop();prepareResolve();assert.equal((await old).status,'cancelled');assert.deepEqual(spoken,[]);
});


test('Android capture stops are scoped to the original stream across delayed startup and rapid re-entry',async()=>{
 const source=(await read('services/AndroidVoiceChat.js')).replace(/^import[^\n]*\n/gm,'').replace(/export (?:const|async function|function) /g, match=>match.replace('export ',''));
 const {create}=await importSource(`export function create(bridge,util){${source}\nreturn {createCapture,registerVoiceVisibility};}`);
 const callbacks=new Map(),requests=[];let nativeStream='';
 const channel={registerMethod:async ({name,method})=>callbacks.set(name,method),callMethod:async(method,operation,...args)=>{
  requests.push({method,operation,args});
  if(method==='startCapture')nativeStream=args[0];
  if(method==='stopCapture'&&nativeStream===args[0])nativeStream='';
  if(method!=='startCapture')callbacks.get('voiceResponse')(operation,true,'');
 }};
 const api=create({createBridge:()=>channel},{});
 const first=api.createCapture(),second=api.createCapture();
 const a=first.start(()=>{});await new Promise(r=>setImmediate(r));const old=requests.find(r=>r.method==='startCapture');
 await first.stop();const b=second.start(()=>{});await new Promise(r=>setImmediate(r));const fresh=requests.filter(r=>r.method==='startCapture').at(-1);
 callbacks.get('voiceResponse')(fresh.operation,true,'aec');await b;
 callbacks.get('voiceResponse')(old.operation,true,'aec');await a;
 assert.equal(nativeStream,fresh.args[0]);assert.ok(requests.filter(r=>r.method==='stopCapture').every(r=>r.args[0]===old.args[0]));
 await second.stop();assert.equal(nativeStream,'');
});

test('ordinary speech cleanup cannot release the local model owned by an active voice session',()=>{
 const f=fixture(),s=f.screen;let releases=0;f.registerSpeechPreparation(()=>{},()=>releases++);s.toggleVoice();
 const before=releases;f.cancelActiveSpeech();assert.equal(releases,before);
 f.suspendActiveVoiceChat();f.cancelActiveSpeech();assert.equal(releases,before+1);s.aboutToDisappear();
});

test('the listening bubble without a transcript follows the bottom once and cancels stale scrolls', async t => {
 const {screen:s}=fixture();
 t.after(()=>s.aboutToDisappear());
 const edges=[];
 s.chatScroller.scrollEdge=edge=>edges.push(edge);
 s.toggleVoice();
 const listening={active:true,status:'正在聆听…',preview:'正在聆听…',previewLabel:''};
 s.voice.report(listening);
 s.voice.report(listening);
 await new Promise(resolve=>setTimeout(resolve,50));
 assert.deepEqual(edges,['bottom']);
 s.voice.report({...listening,preview:'听到你说话了…'});
 s.voice.report({...listening,preview:'实时文字'});
 await new Promise(resolve=>setTimeout(resolve,50));
 assert.deepEqual(edges,['bottom','bottom']);
 s.voice.report({...listening,preview:'另一段文字'});
 s.conversationId='other';
 s.voiceConversationChanged();
 await new Promise(resolve=>setTimeout(resolve,50));
 assert.deepEqual(edges,['bottom','bottom']);
});


test('three documented speech interfaces use their configured request and response without guessing from URL', async () => {
 const {create}=await loadCloudOutput();
 const fixtures=[
   {
     url:'https://tokendance.space/gateway/v1/chat/completions', model:'mimo-v2.5-tts', voice:'mimo_default',
     encoding:'base64', audioPath:'choices[0].message.audio.data',
     template:'{"model":"{{model}}","messages":[{"role":"assistant","content":"{{text}}"}],"audio":{"format":"wav","voice":"{{voice}}"},"stream":false}',
     body:{model:'mimo-v2.5-tts',messages:[{role:'assistant',content:'Text to read'}],
       audio:{format:'wav',voice:'mimo_default'},stream:false},
     bytes:[82,73,70,70],
     result:{choices:[{message:{audio:{data:'UklGRg=='}}}]},
     suffix:'.wav'
   },
   {
     url:'https://tokendance.space/gateway/minimax/v1/t2a_v2',model:'minimax-speech-2.8-turbo',voice:'male-qn-qingse',
     encoding:'hex', audioPath:'data.audio',
     template:'{"model":"{{model}}","text":"{{text}}","stream":false,"output_format":"hex","voice_setting":{"voice_id":"{{voice}}","speed":"{{rate}}","vol":1,"pitch":0},"audio_setting":{"sample_rate":32000,"bitrate":128000,"format":"mp3","channel":1}}',
     body:{model:'minimax-speech-2.8-turbo',text:'Text to read',stream:false,output_format:'hex',
       voice_setting:{voice_id:'male-qn-qingse',speed:1,vol:1,pitch:0},
       audio_setting:{sample_rate:32000,bitrate:128000,format:'mp3',channel:1}},
     bytes:[73,68,51,4],
     result:{base_resp:{status_code:0},data:{audio:'49443304'}},
     suffix:'.mp3'
   },
   {
     url:'https://cn-beijing.maas.qianwenaiapi.com/api/v1/services/audio/tts/SpeechSynthesizer',
     model:'qwen-audio-3.1-tts-flash', voice:'longanhuan_v3.1', encoding:'url', audioPath:'output.audio.url',
     template:'{"model":"{{model}}","input":{"text":"{{text}}","voice":"{{voice}}","format":"wav","sample_rate":24000}}',
     body:{model:'qwen-audio-3.1-tts-flash',input:{text:'Text to read',voice:'longanhuan_v3.1',format:'wav',sample_rate:24000}},
     bytes:[82,73,70,70], suffix:'.wav',
     result:{output:{audio:{url:'http://audio.invalid/result.wav?Signature=a%2Bb'}}}
   }
 ];
 const original = fixtures[0];
 fixtures.push({...original, url:'https://relay.invalid/tts/custom/', model:'model-alias',
   body:{...original.body, model:'model-alias'}});
 for(const fixture of fixtures){
   const requests=[],writes=[],played=[],removed=[];
   let result=fixture.result;
   const http={RequestMethod:{POST:'POST',GET:'GET'},HttpDataType:{ARRAY_BUFFER:1,STRING:2},createHttp:()=>({
     request:async(url,options)=>{
       requests.push({url,options});
       return {responseCode:200,result:options.method==='GET' ? Uint8Array.from(fixture.bytes).buffer : JSON.stringify(result)};
     },
     destroy(){}
   })};
   const fs={OpenMode:{CREATE:1,WRITE_ONLY:2,TRUNC:4},open:async()=>({fd:1}),
     write:async(_fd,data)=>{writes.push([...new Uint8Array(data)]);return data.byteLength;},
     close:async()=>{},unlink:async path=>{removed.push(path);}};
   const player={speechOutput:{play:async path=>{played.push(path);return 'completed';},stop:async()=>{}}};
   const util={Base64Helper:class {decodeSync(input){return Uint8Array.from(Buffer.from(input,'base64'));}}};
   const request={auth:'bearer',keyHeader:'',template:fixture.template,encoding:fixture.encoding,audioPath:fixture.audioPath};
   const output=create(http,fs,player,{...fixture,key:'sample-key',request},util);
   await output.prepare();
   assert.equal(await output.speak('Text to read',1),'completed');
   assert.equal(requests[0].url,fixture.url);
   assert.equal(requests[0].options.expectDataType,http.HttpDataType.STRING);
   if(fixture.encoding==='url'){
     assert.equal(requests[1].url,'https://audio.invalid/result.wav?Signature=a%2Bb');
     assert.equal(requests[1].options.method,'GET');
     assert.equal(requests[1].options.header,undefined);
   }
   assert.deepEqual(JSON.parse(requests[0].options.extraData),fixture.body);
   assert.deepEqual(writes,[fixture.bytes]);
   assert.ok(played[0].endsWith(fixture.suffix));
   assert.deepEqual(removed,played);

   result={base_resp:{status_code:2013,status_msg:'private details'}};
   await assert.rejects(output.speak('Text to read',1),error=>!error.message.includes('private details'));
   assert.equal(played.length,1);
 }
});


test('local narration raises quiet PCM without clipping or reducing already loud samples', async () => {
 const source=(await read('services/LocalNarrationOutput.ets')).replace(/^import\b[\s\S]*?;\r?\n/gm,'');
 const {applyNarrationGain}=await importSource(source);
 function makeWav(samples) {
   const file=Buffer.alloc(44+samples.length*2);
   file.write('RIFF',0);file.writeUInt32LE(file.length-8,4);file.write('WAVEfmt ',8);
   file.writeUInt32LE(16,16);file.writeUInt16LE(1,20);file.writeUInt16LE(1,22);
   file.writeUInt32LE(44100,24);file.writeUInt32LE(88200,28);
   file.writeUInt16LE(2,32);file.writeUInt16LE(16,34);file.write('data',36);
   file.writeUInt32LE(samples.length*2,40);
   samples.forEach((value,i)=>file.writeInt16LE(value,44+i*2));
   return file;
 }
 const pcm=makeWav([0,1000,-1000,2000,-2000]);
 const header=Buffer.from(pcm.subarray(0,44));
 assert.equal(applyNarrationGain(pcm.buffer),true);
 assert.equal(pcm.readInt16LE(46),3000);
 assert.equal(pcm.readInt16LE(52),-6000);
 assert.deepEqual(pcm.subarray(0,44),header);
 const alreadyLoud=makeWav([30000,-30000]);
 assert.equal(applyNarrationGain(alreadyLoud.buffer),false);
 assert.equal(alreadyLoud.readInt16LE(44),30000);
 assert.equal(applyNarrationGain(makeWav([0,0]).buffer),false);
});
