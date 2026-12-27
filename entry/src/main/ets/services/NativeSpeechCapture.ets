
import audio from '@ohos.multimedia.audio';
import { SpeechCapture } from '../models/SpeechModels';
import { currentPlatform } from './CurrentPlatform';
import { VoiceCaptureAdapter } from './AndroidVoiceChat';

// The Harmony SDK interrupt enum values 2/3 are PAUSE and STOP.
// ArkUI-X does not expose these enum constants in shared ArkTS.
const CAPTURE_PAUSE_HINT:number=2;
const CAPTURE_STOP_HINT:number=3;

export class NativeSpeechCapture implements SpeechCapture {
  private generation: number = 0;
  private capturer: audio.AudioCapturer | undefined = undefined;
  private communication: boolean;
  private androidCapture: VoiceCaptureAdapter | undefined = undefined;
  constructor(communication: boolean = false) { this.communication = communication; }

  async start(listener: (buffer: ArrayBuffer) => void, onError?: (message:string)=>void): Promise<void> {
    const generation: number = ++this.generation;
    if(this.communication&&currentPlatform()==='android') {
      const adapter:VoiceCaptureAdapter=(await import('./AndroidVoiceChat')).createCapture();
      if(generation!==this.generation)return;
      this.androidCapture=adapter;
      await adapter.start((buffer:ArrayBuffer)=>{if(generation===this.generation)listener(buffer);},
        (message:string)=>{if(generation===this.generation)onError?.(message);});
      if(generation!==this.generation)await adapter.stop();
      return;
    }
    let capturer: audio.AudioCapturer | undefined;
    try {
      if(this.communication){
        try {const platformAudio=await import('./HarmonyVoiceOutput');console.info('VoiceChat AEC supported: '+platformAudio.echoSupported());}catch {console.info('VoiceChat AEC capability unknown');}
        if(generation!==this.generation)return;
      }
      capturer = await audio.createAudioCapturer({
        streamInfo: { samplingRate: audio.AudioSamplingRate.SAMPLE_RATE_16000, channels: audio.AudioChannel.CHANNEL_1,
          sampleFormat: audio.AudioSampleFormat.SAMPLE_FORMAT_S16LE, encodingType: audio.AudioEncodingType.ENCODING_TYPE_RAW },
        capturerInfo: { source: this.communication ? audio.SourceType.SOURCE_TYPE_VOICE_COMMUNICATION : audio.SourceType.SOURCE_TYPE_MIC, capturerFlags: 0 }
      });
      if (generation !== this.generation) { await this.release(capturer); return; }
      this.capturer = capturer;
      capturer.on('readData', (buffer: ArrayBuffer) => {

        if (generation === this.generation) listener(buffer.slice(0));
      });
      if(this.communication){
        capturer.on('audioInterrupt',(event:audio.InterruptEvent)=>{
          if(generation===this.generation&&(event.hintType===CAPTURE_PAUSE_HINT||
            event.hintType===CAPTURE_STOP_HINT))onError?.('麦克风被其他音频应用中断');
        });
      }
      await capturer.start();
      if(generation!==this.generation||this.capturer!==capturer)await this.release(capturer);
    } catch {
      if (capturer !== undefined && this.capturer === capturer) {
        this.capturer = undefined;
        await this.release(capturer);
      }
      throw new Error('无法启动麦克风，请检查设备录音能力、麦克风权限或占用情况');
    }
  }

  async stop(): Promise<void> {
    this.generation += 1;
    const adapter:VoiceCaptureAdapter|undefined=this.androidCapture;this.androidCapture=undefined;
    if(adapter!==undefined)await adapter.stop();
    const capturer: audio.AudioCapturer | undefined = this.capturer;
    this.capturer = undefined;
    if (capturer !== undefined) await this.release(capturer);
  }

  private async release(capturer: audio.AudioCapturer): Promise<void> {

    try { capturer.off('readData'); } catch {}
    if(this.communication){try{capturer.off('audioInterrupt');}catch{}}
    try { await capturer.stop(); } catch {}
    try { await capturer.release(); } catch {}
  }
}
