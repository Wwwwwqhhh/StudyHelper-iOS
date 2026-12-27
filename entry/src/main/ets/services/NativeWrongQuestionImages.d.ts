import { RuntimePlatform } from './RuntimePlatform';
import { common } from '@kit.AbilityKit';
export declare function pickWrongQuestionImage(context: common.Context, platform: RuntimePlatform, camera: boolean): Promise<string|null>;
export declare function removeWrongQuestionImage(context: common.Context, platform: RuntimePlatform, path: string): Promise<void>;
export declare function backgroundStudyHelper(context: common.Context, platform: RuntimePlatform): Promise<void>;
