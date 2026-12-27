export interface IOSSpeechCapture {
  drainsOnStop?: boolean;
  start(listener: (buffer: ArrayBuffer) => void, onError?: (message: string) => void): Promise<void>;
  stop(onTail?: (buffer: ArrayBuffer) => void): Promise<void>;
}
export declare function requestMicrophone(): Promise<boolean>;
export declare function createIOSSpeechCapture(): IOSSpeechCapture;
