
export const open: (directory: string) => Promise<string>;
export const accept: (handle: string, pcm: ArrayBuffer, final: boolean) => Promise<string>;
export const close: (handle: string) => Promise<string>;

export const synthesize: (directory: string, text: string, path: string, speed: number) => Promise<void>;
