
import { common } from '@kit.AbilityKit';
import abilityAccessCtrl from '@ohos.abilityAccessCtrl';
import { currentPlatform } from './CurrentPlatform';
import { SpeechDependencies, SpeechSystemSession, SpeechCapture } from '../models/SpeechModels';
import { SpeechCloudTransport } from './SpeechCloudTransport';
import { loadSystemSpeech } from './NativeSpeechLoader';
import { localSpeechModelStore } from './LocalSpeechModelStore';

class NativeSpeechDependencies implements SpeechDependencies {
  private context: common.Context;
  cloud: SpeechCloudTransport = new SpeechCloudTransport();
  constructor(context: common.Context) { this.context = context; }
  /** @throws {Error} Permission API failures propagate to SpeechSession's recording error handling. */
  async permission(): Promise<boolean> {
    if (currentPlatform() === 'ios') {
      const ios = await import('./IOSSpeechCapture');
      return await ios.requestMicrophone();
    }
    if (currentPlatform() === 'unsupported') throw new Error('当前平台不支持录音');
    const result = await abilityAccessCtrl.createAtManager().requestPermissionsFromUser(this.context, ['ohos.permission.MICROPHONE']);
    return result.authResults.length === 1 && result.authResults[0] === 0;
  }
  async system(): Promise<SpeechSystemSession> {
    const directory: string = await localSpeechModelStore.requireReady(this.context);
    return await loadSystemSpeech(currentPlatform(), directory);
  }
  capture(): SpeechCapture { return new PlatformSpeechCapture(); }
}


class PlatformSpeechCapture implements SpeechCapture {
  drainsOnStop: boolean = currentPlatform() === 'ios';
  private captureInstance: SpeechCapture | undefined = undefined;
  private generation: number = 0;
  async start(listener: (buffer: ArrayBuffer) => void, onError?: (message: string) => void): Promise<void> {
    const revision: number = ++this.generation;
    let capture: SpeechCapture;
    if (currentPlatform() === 'ios') {
      const ios = await import('./IOSSpeechCapture');
      capture = ios.createIOSSpeechCapture() as SpeechCapture;
    } else if (currentPlatform() === 'android' || currentPlatform() === 'harmony') {
      const native = await import('./NativeSpeechCapture');
      capture = new native.NativeSpeechCapture();
    } else throw new Error('当前平台不支持录音');
    if (revision !== this.generation) return;
    this.captureInstance = capture;
    await capture.start(listener, onError);

    if (revision !== this.generation && !this.drainsOnStop) await capture.stop();
  }
  async stop(onTail?: (buffer: ArrayBuffer) => void): Promise<void> {
    this.generation++;
    const capture: SpeechCapture | undefined = this.captureInstance;
    this.captureInstance = undefined;
    if (capture !== undefined) await capture.stop(onTail);
  }
}

export function nativeSpeechDependencies(context: common.Context): SpeechDependencies {
  return new NativeSpeechDependencies(context);
}
