import { RuntimePlatform } from './RuntimePlatform';

import { common } from '@kit.AbilityKit';

export interface PickedChatFile {
  name: string;
  text: string;
  base64?: string;
}

export declare function pickChatAttachment(context: common.Context, platform: RuntimePlatform): Promise<PickedChatFile | null>;
