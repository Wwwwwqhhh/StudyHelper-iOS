import { RuntimePlatform } from './RuntimePlatform';

export interface NativeSpeechEvent { state: string; text: string; }
export interface NativeSpeechSession {
  requiresPcm: boolean;
  start(id: string, listener: (event: NativeSpeechEvent) => void, autoStop?: boolean, hotwords?: string[]): Promise<void>;
  write(bytes: Uint8Array): void;
  writeBuffered?(bytes: Uint8Array): Promise<void>;
  finish(): Promise<void>;
  cancel(): void;
}
export declare function loadSystemSpeech(platform: RuntimePlatform, directory: string): Promise<NativeSpeechSession>;
export declare function prepareLocalSpeech(platform: RuntimePlatform, directory: string): Promise<void>;
export declare function releaseLocalSpeech(): Promise<void>;
