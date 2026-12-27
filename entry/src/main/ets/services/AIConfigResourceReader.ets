
import resourceManager from '@ohos.resourceManager';
import { decodeAIConfigUtf8 } from './AITextEncoding';
import { AIConfigReader } from '../models/AIConfigModels';


export class AIConfigResourceReader implements AIConfigReader {
  private manager: resourceManager.ResourceManager;
  private useLocalConfig: boolean;

  constructor(manager: resourceManager.ResourceManager, useLocalConfig: boolean = false) {
    this.manager = manager;
    this.useLocalConfig = useLocalConfig;
  }

  /** @throws {Error} Resource failures propagate to AIConfigService's configuration error handling. */
  async readConfigText(): Promise<string> {
    let bytes: Uint8Array | undefined = undefined;
    if (this.useLocalConfig) {
      try {
        bytes = await this.manager.getRawFileContent('ai-config.local.json');
      } catch {

      }
    }
    if (bytes === undefined) {
      bytes = await this.manager.getRawFileContent('ai-config.json');
    }
    try {
      return decodeAIConfigUtf8(bytes);
    } catch {
      throw new Error('AI resource decoding failed');
    }
  }
}
