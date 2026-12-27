export interface VoiceCaptureAdapter {
  start(listener: (buffer: ArrayBuffer) => void, onError?: (message: string) => void): Promise<void>;
  stop(): Promise<void>;
}
export interface NativeVoiceOutput {
  play(path: string, mediaVolume?: boolean): Promise<string>;
  stop(): Promise<void>;
}
export declare function createCapture(): VoiceCaptureAdapter;
export declare const speechOutput: NativeVoiceOutput;

export declare function registerVoiceVisibility(callback: (visible: boolean) => void): Promise<() => void>;
