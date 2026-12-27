

export type SpeechMode = 'system' | 'cloud';

export interface SpeechCloudConfig {
  url: string;
  model: string;
  credentialId: string;
}

export interface SpeechViewState {

  phase: string;
  text: string;
  error: string;
  seconds: number;
}

export interface SpeechEvent {
  state: string;
  text: string;
}

export interface SpeechSystemSession {
  requiresPcm: boolean;
  start(id: string, listener: (event: SpeechEvent) => void, autoStop?: boolean, hotwords?: string[]): Promise<void>;
  write(bytes: Uint8Array): void;
  writeBuffered?(bytes: Uint8Array): Promise<void>;
  finish(): Promise<void>;
  cancel(): void;
}

export interface SpeechCapture {
  drainsOnStop?: boolean;

  start(listener: (buffer: ArrayBuffer) => void, onError?: (message: string) => void): Promise<void>;
  stop(onTail?: (buffer: ArrayBuffer) => void): Promise<void>;
}

export interface SpeechCloudClient {
  transcribe(config: SpeechCloudConfig, key: string, wav: ArrayBuffer): Promise<string>;
  cancel(): void;
}

export interface SpeechDependencies {
  permission(): Promise<boolean>;
  system(): Promise<SpeechSystemSession>;
  capture(): SpeechCapture;
  cloud: SpeechCloudClient;
}
