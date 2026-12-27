export interface NativeRuntimeBindings { TextEncoder: Object; TextDecoder: Object; URL: Object; URLSearchParams: Object; fillBytes(length: number): Uint8Array; randomUUID(): string; }
export declare function installRuntime(bindings: NativeRuntimeBindings): void;
