export declare function iosCall(operation: string, args?: Object, timeoutMs?: number): Promise<Object>;
export declare function onIOSEvent(topic: string, listener: (value: string) => void): Promise<() => void>;
