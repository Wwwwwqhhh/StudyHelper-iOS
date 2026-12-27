import { AIConfigReader, AIConfigResult, AIModelProfile, AIConfiguration, AIConfigPersistence } from '../models/AIConfigModels';
import { copyAIConfig, parseAIConfig } from './AIConfigParser';

export class AIConfigService {
  private result: AIConfigResult = { status: 'loading', message: '正在读取模型配置' };
  private initialization: Promise<void> | undefined = undefined;
  private persistence: AIConfigPersistence | undefined = undefined;
  private revision: number = 0;


  initialize(reader: AIConfigReader, persistence?: AIConfigPersistence): Promise<void> {
    if (this.initialization === undefined) {
      this.persistence = persistence;
      this.initialization = this.load(reader);
    }
    return this.initialization;
  }

  private async load(reader: AIConfigReader): Promise<void> {
    try {
      const saved: string | undefined = this.persistence === undefined ? undefined :
        await this.persistence.readConfigText();

      this.result = parseAIConfig(saved === undefined ? await reader.readConfigText() : saved);
      this.revision += 1;
    } catch {
      this.result = { status: 'read-error', message: '无法读取模型配置文件' };
    }
  }

  async saveConfiguration(config: AIConfiguration): Promise<boolean> {
    const result: AIConfigResult = parseAIConfig(JSON.stringify(config));
    if (result.status !== 'configured') {
      return false;
    }
    return this.persistResult(result);
  }

  async clearConfiguration(): Promise<boolean> {

    const blank: AIConfiguration = {
      schemaVersion: 1, activeProfile: 'custom', connectTimeoutMs: 10000, readTimeoutMs: 60000,
      profiles: [{ id: 'custom', displayName: '自定义模型', provider: '', protocol: '',
        baseUrl: '', model: '', credentialId: '', supportsAudioInput: false, supportsToolCalling: false }]
    };
    return this.persistResult(parseAIConfig(JSON.stringify(blank)));
  }

  private async persistResult(result: AIConfigResult): Promise<boolean> {
    if (this.persistence === undefined || result.config === undefined ||
      (result.status !== 'configured' && result.status !== 'unconfigured')) {
      return false;
    }
    try {

      await this.persistence.saveConfigText(JSON.stringify(result.config, null, 2));
      this.result = result;
      this.revision += 1;
      return true;
    } catch {
      return false;
    }
  }

  getResult(): AIConfigResult {

    const result: AIConfigResult = { status: this.result.status, message: this.result.message };
    if (this.result.config !== undefined) {
      result.config = copyAIConfig(this.result.config);
    }
    return result;
  }

  getVersion(): number { return this.revision; }

  getActiveProfile(): AIModelProfile | undefined {
    const result: AIConfigResult = this.getResult();
    if (result.status !== 'configured' || result.config === undefined) {
      return undefined;
    }
    return result.config.profiles.find(
      (profile: AIModelProfile): boolean => profile.id === result.config?.activeProfile);
  }
}

export const aiConfigService: AIConfigService = new AIConfigService();
