import { common } from '@kit.AbilityKit';
import { DemoMessage } from '../models/StudyModels';
import { SpeechCapture, SpeechCloudConfig, SpeechDependencies, SpeechEvent, SpeechMode, SpeechSystemSession } from '../models/SpeechModels';
import { nativeSpeechDependencies } from './NativeSpeechDependencies';
import { NativeSpeechCapture } from './NativeSpeechCapture';
import { currentPlatform } from './CurrentPlatform';
import { readDefaultSpeechMode } from './SpeechRecordingPreferences';
import { speechConfigStore } from './SpeechConfigStore';
import { readSpeechHotwords } from './SpeechHotwordStore';
import { activeSpeechHotwords } from './SpeechHotwords';
import { SPEECH_MAX_PCM_BYTES, speechWav } from './SpeechProtocol';
import { TextToSpeechService, speechReplyText, VOICE_CHAT_RATE } from './TextToSpeechService';
import { StreamingSpeechUtterance, StreamingSpeechResult } from './StreamingSpeechUtterance';
import { SpeechInputLevel } from './SpeechInputLevel';

export interface VoiceChatView {
  active: boolean;
  status: string;
  preview: string;
  previewLabel: string;
}
interface Utterance { pieces: ArrayBuffer[]; live?: StreamingSpeechUtterance; result?: Promise<StreamingSpeechResult>; }
interface CapturedFrame { buffer: ArrayBuffer; rms: number; }
const PCM_BYTES_PER_SECOND:number=32000;
const START_BUFFER_BYTES:number=8*PCM_BYTES_PER_SECOND;
const MAX_UTTERANCE_MS:number=40000;
const MAX_UTTERANCE_BYTES:number=MAX_UTTERANCE_MS*PCM_BYTES_PER_SECOND/1000;
const LOCAL_TEXT_IDLE_MS:number=2500;
const END_PAUSE_MS:number=900;
const LOCAL_FINAL_TIMEOUT_MS:number=8000;
const voiceChatSpeechOutput:TextToSpeechService=new TextToSpeechService();

// Recognition jobs belong to the conversation. The microphone can be closed
// between turns without cancelling already captured speech.
export class VoiceChatController {
  private report: (view:VoiceChatView)=>void;
  private send: (text:string,accepted:(id:number)=>void)=>Promise<void>;
  private inputLevel: SpeechInputLevel;
  private output: TextToSpeechService = voiceChatSpeechOutput;
  private enabled: boolean = false;
  private suspended: boolean = false;
  private starting: boolean = false;
  private listening: boolean = false;
  private receivedPcm: boolean = false;
  private captureTimer: number = -1;
  private utteranceTimer: number = -1;
  private textIdleTimer: number = -1;
  private utteranceRevision: number = 0;
  private lastPartial: string = '';
  private context: common.Context | undefined = undefined;
  private titles: string[] = [];
  private dependencies: SpeechDependencies | undefined = undefined;
  private capture: SpeechCapture | undefined = undefined;
  private system: SpeechSystemSession | undefined = undefined;
  private mode: SpeechMode = 'system';
  private config: SpeechCloudConfig = {url:'',model:'',credentialId:''};
  private key: string = '';
  private hotwords: string[] = [];
  private generation: number = 0;
  private stream: number = 0;
  private microphoneRevision: number = 0;
  private inputPaused: boolean = false;
  private cleanup: Promise<void> = Promise.resolve();
  private preRoll: ArrayBuffer[] = [];
  private preBytes: number = 0;
  private utterance: ArrayBuffer[] = [];
  private utteranceBytes: number = 0;
  private voiceMs: number = 0;
  private silenceMs: number = 0;
  private resumedVoiceMs: number = 0;
  private noise: number = 100;
  private noiseWindowMs: number = 0;
  private noiseWindowMin: number = Infinity;
  private lastWindowMin: number = 0;
  private peak: number = 0;
  private tailLevel: number = 0;
  private stableTailMs: number = 0;
  private live: StreamingSpeechUtterance | undefined = undefined;
  private decoding: Utterance | undefined = undefined;
  private pending: string = '';
  private sending: boolean = false;
  private awaitingId: number = 0;
  private suppressReply: boolean = false;
  private canSend: boolean = false;
  private waitingReason: string = '';
  private messages: DemoMessage[] = [];
  private speaking: boolean = false;
  private narrationError: string = '';
  private playback: number = 0;
  private error: string = '';
  private retryTimer: number = -1;
  private retries: number = 0;
  constructor(report:(view:VoiceChatView)=>void,send:(text:string,accepted:(id:number)=>void)=>Promise<void>,
    onInputLevel: (level: number) => void = () => {}) {
    this.report=report;this.send=send;this.inputLevel=new SpeechInputLevel(onInputLevel);
  }
  active(): boolean { return this.enabled; }
  ownsModel(): boolean { return this.enabled&&!this.suspended; }
  private publish(): void {
    let status: string = this.listening?'正在聆听…':'正在开启麦克风…';
    if (this.error) status = this.error;
    else if (this.suspended) status = '语音聊天已暂停';
    else if (this.narrationError) status = this.narrationError;
    else if (this.starting) status = this.receivedPcm?'已开始收音，正在准备识别…':'正在开启麦克风…';
    else if (this.speaking) status = '正在播报…';
    else if (this.decoding !== undefined) status = '正在识别…';
    else if (this.pending.length>0) status = this.waitingReason || (this.sending?'正在发送…':'已识别，等待发送…');
    else if (this.awaitingId>0 || this.sending || !this.canSend) status = '正在思考…';
    let preview: string = ''; let label: string = '';
    if (this.utterance.length>0 || this.decoding !== undefined) {
      const showing:StreamingSpeechUtterance|undefined=this.live??this.decoding?.live;
      preview=showing?.text()||'听到你说话了…';label=this.mode==='cloud'&&this.utterance.length>0?'正在聆听':'正在识别';
    } else if (this.pending.length>0) {
      preview = this.pending; label = this.waitingReason || (this.sending?'正在发送':'已听到 · 等待处理');
    }
    if (!preview && status === '正在聆听…') preview = status;
    this.report({active:this.enabled,status:this.enabled?status:'',preview:this.enabled?preview:'',previewLabel:label});
  }
  async start(context: common.Context, titles: string[]): Promise<void> {
    if (this.enabled) return;
    this.enabled=true; this.suspended=false; this.generation++; this.context=context; this.titles=titles;
    this.retries=0; this.error=''; await this.openCapture();
  }
  private async openCapture(reuseRecognition: boolean = false): Promise<void> {
    if (!this.enabled || this.suspended || this.inputPaused || this.starting || this.listening || this.context===undefined) return;
    const token: number=reuseRecognition ? this.stream : ++this.stream;
    const revision: number=++this.microphoneRevision;
    const current = (): boolean => this.valid(token) && revision === this.microphoneRevision;
    const context: common.Context=this.context;
    this.starting=true; this.publish();
    try {
      await this.cleanup;
      if (!current()) return;
      const deps: SpeechDependencies=reuseRecognition && this.dependencies ? this.dependencies : nativeSpeechDependencies(context);
      this.dependencies=deps;
      if (!reuseRecognition && !await deps.permission()) throw new Error('未获得麦克风权限');
      if (!current()) return;
      const platform=currentPlatform();
      if(platform!=='android'&&platform!=='harmony'&&platform!=='ios')throw new Error('当前平台暂不支持连续语音聊天');
      const capture:SpeechCapture=platform==='ios'?deps.capture():new NativeSpeechCapture(true);
      const buffered:CapturedFrame[]=[];
      let bufferedBytes:number=0;let overflow:boolean=false;let ready:boolean=false;
      const began:number=Date.now();
      this.capture=capture;
      this.captureTimer=setTimeout(()=>{
        if(current()&&!this.receivedPcm)this.captureFailed('麦克风未收到音频，正在尝试重连');
      },5000);
      // Open the microphone as soon as permission is ready. Configuration and
      // model warmup can finish later without discarding the first words.
      const captureReady:Promise<void>=capture.start((buffer:ArrayBuffer)=>{
        if(!current()||buffer.byteLength<2||buffer.byteLength%2!==0)return;
        this.inputLevel.accept(buffer, (frame: ArrayBuffer, rms: number): boolean => {
          const first:boolean=!this.receivedPcm;
          if(first){
            this.receivedPcm=true;clearTimeout(this.captureTimer);
            console.info('VoiceChat first PCM ms: '+(Date.now()-began).toString());
            if(ready){this.starting=false;this.listening=true;this.retries=0;}
            this.publish();
          }
          if(ready){this.audio(frame,rms);}
          else if(bufferedBytes+frame.byteLength<=START_BUFFER_BYTES&&!overflow){buffered.push({buffer:frame,rms:rms});bufferedBytes+=frame.byteLength;}
          else {overflow=true;buffered.length=0;}
          return current();
        });
      },(message:string)=>{if(current())this.captureFailed(message);});
      if (reuseRecognition) await captureReady;
      else await Promise.all([captureReady,this.prepareRecognition(context,deps,token)]);
      if(!current())return;
      ready=true;
      if(this.receivedPcm){
        this.starting=false;this.listening=true;this.retries=0;
        if(overflow)this.error='语音准备时间较长，请再说一次';
        else for(const frame of buffered) {
          if (!current()) break;
          this.audio(frame.buffer,frame.rms);
        }
      }
      buffered.length=0;
      this.publish();
    } catch(error) { if(current())this.captureFailed((error as Error).message || '语音聊天启动失败'); }
  }
  private async prepareRecognition(context:common.Context,deps:SpeechDependencies,token:number):Promise<void> {
    const mode:SpeechMode=await readDefaultSpeechMode(context);
    if(!this.valid(token))return;this.mode=mode;this.hotwords=[];
    if (this.mode==='cloud') {
      await speechConfigStore.initialize(context);
      const config:SpeechCloudConfig=speechConfigStore.getEffectiveConfig();const key:string=await speechConfigStore.resolveKey(config);
      if(!this.valid(token))return;this.config=config;this.key=key;
      if (!config.url || !config.model || !key) throw new Error('请先配置云端语音识别');
    } else {
      // Only local recognition needs the Paraformer model and streaming decoder.
      const words:string[]=activeSpeechHotwords(await readSpeechHotwords(context),this.titles);
      if(!this.valid(token))return;this.hotwords=words;
      let check:SpeechSystemSession|undefined=undefined;
      try {
        check=await deps.system();if(!this.valid(token)){check.cancel();return;}
        this.system=check;
        await check.start('voicepreview'+Date.now().toString(),(_event:SpeechEvent)=>{},false,this.hotwords);
      }finally{check?.cancel();if(this.system===check)this.system=undefined;}
    }
    if (!this.valid(token)) return;
  }
  private valid(token:number):boolean {return this.enabled&&!this.suspended&&token===this.stream;}
  private captureFailed(message:string):void {
    this.releaseCapture();this.error=message;this.publish();
    if(this.enabled&&!this.suspended&&this.retries<2&&!/权限|配置|模型|不支持/.test(message)) {
      this.retries++; this.retryTimer=setTimeout(()=>{this.openCapture();},1000*this.retries);
    }
  }
  private audio(buffer:ArrayBuffer,rms:number):void {
    const ms:number=buffer.byteLength/32;
    this.noiseWindowMin = Math.min(this.noiseWindowMin, rms);
    this.noiseWindowMs += ms;
    if (this.noiseWindowMs >= 1000) {
      this.lastWindowMin = this.noiseWindowMin;
      this.noiseWindowMin = Infinity;
      this.noiseWindowMs = 0;
    }
    if(this.utterance.length>0){
      // A steady, lower-level tail after a louder utterance is often fan or
      // traffic noise. Learn it even while waiting for the current boundary.
      if(rms<=this.peak*0.8){
        if(Math.abs(rms-this.tailLevel)<=Math.max(35,this.tailLevel*0.15))this.stableTailMs+=ms;
        else this.stableTailMs=ms;
        this.tailLevel=rms;
        if(this.stableTailMs>=420)this.noise=Math.max(this.noise,rms);
      }else this.stableTailMs=0;
    }
    const voiced:boolean=rms>Math.max(320,this.noise*2.4);
    if(this.utterance.length===0) {
      if(!voiced){this.noise=this.noise*0.97+rms*0.03;this.pushPreRoll(buffer);return;}
      // Pre-roll protects the first syllable but does not count against the speaking limit.
      this.utterance=this.preRoll;this.utteranceBytes=0;this.preRoll=[];this.preBytes=0;
      this.voiceMs=0;this.silenceMs=0;this.resumedVoiceMs=0;this.peak=0;this.tailLevel=0;this.stableTailMs=0;this.error='';
      this.narrationError='';
      this.startUtteranceDeadline();
    }
    this.utterance.push(buffer);this.utteranceBytes+=buffer.byteLength;
    if(voiced){
      this.peak=Math.max(rms,this.peak);
      this.voiceMs+=ms;
      // A short click during the pause must not restart the entire silence timer.
      if (this.silenceMs > 0) {
        this.resumedVoiceMs += ms;
        if (this.resumedVoiceMs >= 120) {
          this.silenceMs = 0;
          this.resumedVoiceMs = 0;
        }
      }
      if(this.voiceMs>=100&&this.voiceMs-ms<100)this.publish();
    }else {
      this.resumedVoiceMs=0;
      this.silenceMs+=ms;
    }
    if(this.live!==undefined)this.live.append(buffer);
    else if(this.mode==='system'&&this.voiceMs>=100&&this.dependencies!==undefined){
      const token:number=this.stream;
      const revision:number=this.utteranceRevision;
      const live:StreamingSpeechUtterance=new StreamingSpeechUtterance(this.dependencies,this.hotwords,()=>{
        if(!this.valid(token))return;
        if(revision===this.utteranceRevision)this.trackPartial(revision);
        this.publish();
      });
      this.live=live;for(const piece of this.utterance)live.append(piece);
    }
    if(this.silenceMs>=END_PAUSE_MS && this.resumedVoiceMs===0)this.finishUtterance('silence');
    else if(this.utteranceBytes>=MAX_UTTERANCE_BYTES)this.finishUtterance('audio-limit');
  }
  private startUtteranceDeadline():void {
    const revision:number=++this.utteranceRevision;const stream:number=this.stream;
    this.utteranceTimer=setTimeout(()=>{
      if(this.valid(stream)&&revision===this.utteranceRevision)this.finishUtterance('time-limit');
    },MAX_UTTERANCE_MS);
  }
  private trackPartial(revision:number):void {
    const text:string=this.live?.text()??'';
    if(!text||text===this.lastPartial)return;
    this.lastPartial=text;
    this.scheduleTextIdle(revision);
  }
  private scheduleTextIdle(revision:number):void {
    const stream:number=this.stream;
    const voicedMs:number=this.voiceMs;
    clearTimeout(this.textIdleTimer);
    this.textIdleTimer=setTimeout(()=>{
      if(!this.valid(stream)||revision!==this.utteranceRevision)return;
      // A slow local decoder must not cut off an ongoing utterance.
      if(this.voiceMs>voicedMs)this.scheduleTextIdle(revision);
      else this.finishUtterance('text-idle');
    },LOCAL_TEXT_IDLE_MS);
  }
  private clearUtteranceTimers():void {
    clearTimeout(this.utteranceTimer);clearTimeout(this.textIdleTimer);
    this.utteranceRevision++;this.lastPartial='';
  }
  private pushPreRoll(buffer:ArrayBuffer):void {
    this.preRoll.push(buffer);this.preBytes+=buffer.byteLength;
    while(this.preBytes>16000&&this.preRoll.length>1){this.preBytes-=this.preRoll[0].byteLength;this.preRoll.shift();}
  }
  private finishUtterance(reason:string):void {
    // A full segment without a pause may be sustained background sound.
    // Learn the floor from the last complete second, not from a single peak.
    if (reason === 'audio-limit' || reason === 'time-limit') {
      this.noise = Math.max(this.noise, this.lastWindowMin * 0.6);
    }
    const pieces:ArrayBuffer[]=this.utterance;const live:StreamingSpeechUtterance|undefined=this.live;
    // A recognizer that already produced words is stronger evidence than the
    // amplitude counter, which can undercount quiet speech.
    const valid:boolean=this.voiceMs>=300||!!live?.text();
    this.clearUtteranceTimers();
    this.live=undefined;this.utterance=[];this.utteranceBytes=0;this.voiceMs=0;this.silenceMs=0;
    if (!valid || (this.mode === 'system' && live === undefined)) {
      live?.cancel();
      this.publish();
      return;
    }
    // A completed utterance owns the turn up to the end of the spoken reply.
    this.inputPaused = true;
    this.closeMicrophone();
    const utterance: Utterance = {pieces, live, result: live?.finish()};
    this.decoding = utterance;
    this.publish();
    this.recognize(utterance);
  }
  private async recognize(utterance: Utterance):Promise<void> {
    const deps:SpeechDependencies|undefined=this.dependencies;
    if(deps===undefined){this.decoding=undefined;this.resumeInput();return;}
    const token:number=this.stream;
    try {
      let text:string='';
      if(this.mode==='system'){
        if(utterance.result===undefined)throw new Error('本地实时识别未准备好');
        const result:StreamingSpeechResult=await this.waitForLocalResult(utterance.result);
        if(result.error)throw new Error(result.error);
        text=result.text;
      }else{
        console.info('VoiceChat cloud transcription started');
        let chunk:ArrayBuffer[]=[];let size:number=0;
        for(const piece of utterance.pieces){
          for(let offset=0;offset<piece.byteLength;){
            if(!this.valid(token))return;
            const count:number=Math.min(piece.byteLength-offset,SPEECH_MAX_PCM_BYTES-size);
            chunk.push(piece.slice(offset,offset+count));size+=count;offset+=count;
            if(size===SPEECH_MAX_PCM_BYTES){text+=await deps.cloud.transcribe(this.config,this.key,speechWav(chunk))+' ';chunk=[];size=0;}
          }
        }
        if(size>0)text+=await deps.cloud.transcribe(this.config,this.key,speechWav(chunk));
      }
      if(!this.valid(token))return;
      text=text.trim();
      if(!text)throw new Error('没有识别到可发送的文字，请再说一次');
      if(text.length>4000)throw new Error('语音文字过长，请缩短发言');
      this.error='';this.pending=text;
    }catch(error){if(this.valid(token))this.error=(error as Error).message||'语音识别失败';}
    finally{
      utterance.live?.cancel();
      if (this.valid(token)) {
        this.decoding = undefined;
        if (this.pending) this.pump();
        else this.resumeInput();
        this.publish();
      }
    }
  }
  private async waitForLocalResult(result:Promise<StreamingSpeechResult>):Promise<StreamingSpeechResult> {
    let timer:number=-1;
    try {
      const timeout:Promise<StreamingSpeechResult>=new Promise<StreamingSpeechResult>((_resolve,reject)=>{
        timer=setTimeout(()=>reject(new Error('本地识别未返回最终文字，请再说一次')),LOCAL_FINAL_TIMEOUT_MS);
      });
      return await Promise.race([result,timeout]);
    }finally{clearTimeout(timer);}
  }
  update(canSend:boolean,messages:DemoMessage[],waitingReason:string=''):void {
    this.canSend=canSend;this.messages=messages;this.waitingReason=waitingReason;
    if(this.enabled){this.pump();this.publish();}
  }
  private async pump():Promise<void> {
    if (!this.enabled || this.suspended || !this.inputPaused || this.sending ||
      this.speaking || this.decoding !== undefined || !this.canSend) return;
    if (this.awaitingId > 0) {
      const reply:DemoMessage|undefined=this.messages.find((message:DemoMessage):boolean=>message.id===this.awaitingId+1);
      const interrupted:boolean=this.messages.some((message:DemoMessage):boolean=>
        message.id===this.awaitingId&&message.role==='user'&&message.status==='interrupted');
      if (!reply && !interrupted) return;
      this.awaitingId=0;
      const suppress:boolean=this.suppressReply;
      this.suppressReply=false;
      const text:string=!suppress && reply?.role==='assistant' ? speechReplyText(reply.text) : '';
      if (text) this.play(text);
      else this.resumeInput();
      return;
    }
    if (!this.pending) return;
    this.sending=true;
    this.suppressReply=false;
    const generation:number=this.generation;
    const text:string=this.pending;
    let accepted:boolean=false;
    try {
      await this.send(text,(id:number)=>{
        if(this.enabled && generation===this.generation){
          accepted=true;
          this.awaitingId=id;
          this.pending='';
          this.publish();
        }
      });
    } catch {
      if(generation===this.generation)this.error='语音消息提交失败';
    } finally {
      if (generation===this.generation) {
        this.sending=false;
        if (accepted) this.pump();
        else {
          this.pending='';
          this.error='消息未提交，请检查连接后重试';
          this.resumeInput();
        }
        this.publish();
      }
    }
  }
  private async play(text:string):Promise<void> {
    this.narrationError='';
    const token:number=++this.playback;
    this.speaking=true;
    this.publish();
    await this.cleanup;
    if(token!==this.playback)return;
    console.info('VoiceChat playback requested');
    const result=await this.output.speak(text, {rate:VOICE_CHAT_RATE}, this.context);
    if(token!==this.playback)return;
    console.info('VoiceChat playback result: '+result.status);
    this.speaking=false;
    if(result.status==='failed')this.narrationError='朗读失败，'+(result.message||'请检查本地朗读模型');
    this.resumeInput();
    this.publish();
  }
  private resumeInput(): void {
    if (!this.enabled || this.suspended || !this.inputPaused) return;
    this.inputPaused=false;
    this.openCapture(this.dependencies !== undefined);
  }
  private closeMicrophone(): void {
    this.microphoneRevision++;
    this.starting=false;this.listening=false;this.receivedPcm=false;
    this.inputLevel.reset();
    clearTimeout(this.captureTimer);
    this.preRoll=[];this.preBytes=0;
    const capture:SpeechCapture|undefined=this.capture;this.capture=undefined;
    const captureStop:Promise<void>=capture===undefined?Promise.resolve():capture.stop().catch(()=>{});
    this.cleanup=Promise.all([this.cleanup,captureStop]).then(()=>{});
  }
  private releaseCapture(disposeOutput: boolean = false):void {
    this.stream++;this.inputPaused=false;
    this.closeMicrophone();
    this.narrationError='';
    this.noise=100;this.peak=0;this.tailLevel=0;this.stableTailMs=0;
    this.noiseWindowMs=0;this.noiseWindowMin=Infinity;this.lastWindowMin=0;
    clearTimeout(this.retryTimer);this.clearUtteranceTimers();
    this.system?.cancel();this.system=undefined;this.dependencies?.cloud.cancel();this.dependencies=undefined;
    this.utterance=[];this.utteranceBytes=0;this.preRoll=[];this.preBytes=0;this.voiceMs=0;this.silenceMs=0;
    this.live?.cancel();this.live=undefined;this.decoding?.live?.cancel();this.decoding=undefined;
    this.key='';
    if (this.speaking || disposeOutput) {
      this.playback++;
      this.speaking = false;
      const outputStop: Promise<void> = disposeOutput ? this.output.dispose() : this.output.stop();
      this.cleanup = Promise.all([this.cleanup, outputStop.catch(() => {})]).then(() => {});
    }
  }
  suspend():void {if(!this.enabled||this.suspended)return;this.suspended=true;this.canSend=false;if(this.awaitingId>0||this.sending)this.suppressReply=true;this.releaseCapture();this.publish();}
  resume():void {
    if (!this.enabled || !this.suspended) return;
    this.suspended=false;
    this.retries=0;
    this.inputPaused = this.awaitingId > 0 || this.sending || this.pending.length > 0;
    if (this.inputPaused) this.pump();
    else this.openCapture();
    this.publish();
  }
  stop():void {
    this.enabled=false;this.suspended=false;this.generation++;this.releaseCapture(true);this.pending='';this.awaitingId=0;this.suppressReply=false;this.sending=false;this.error='';
    this.publish();
  }
}
