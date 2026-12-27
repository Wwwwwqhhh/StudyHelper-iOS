export type RuntimePlatform = 'android' | 'harmony' | 'ios' | 'unsupported';
export declare function resolveRuntimePlatform(osFullName: string): RuntimePlatform;
export declare function requireRuntimePlatform(platform: RuntimePlatform): RuntimePlatform;
