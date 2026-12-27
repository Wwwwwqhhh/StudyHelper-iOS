export interface NativeVoiceOutput {
  play(path: string, mediaVolume?: boolean): Promise<string>;
  stop(): Promise<void>;
}
export declare const speechOutput: NativeVoiceOutput;

export declare function echoSupported(): boolean;
