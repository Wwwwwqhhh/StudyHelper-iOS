import fs from '@ohos.file.fs';
import preferences from '@ohos.data.preferences';
import { common } from '@kit.AbilityKit';
import { SpeechCloudConfig } from '../models/SpeechModels';
import { AIModelProfile } from '../models/AIConfigModels';
import { matchesSpeechService, speechTranscriptionUrl, validateSpeechModel } from './SpeechProtocol';
import { aiConfigService } from './AIConfigService';
import { aiCredentialStore } from './AICredentialStore';

export class SpeechConfigStore {
  private config: SpeechCloudConfig = { url: '', model: '', credentialId: '' };
  private secrets: preferences.Preferences | undefined = undefined;
  private path: string = '';
  private initializing: Promise<void> | undefined = undefined;
  private saving: boolean = false;

  initialize(context: common.Context): Promise<void> {


    if (this.initializing === undefined) this.initializing = this.load(context).catch((error: Error) => {
      this.initializing = undefined;
      throw error;
    });
    return this.initializing;
  }

  private async load(context: common.Context): Promise<void> {
    try {
      this.path = context.filesDir + '/speech-settings.json';
      this.secrets = await preferences.getPreferences(context, 'speech-recognition-credentials');
      let present: boolean = false;
      present = await fs.access(this.path);


      if (!present) return;
      const value: SpeechCloudConfig = JSON.parse(await fs.readText(this.path)) as SpeechCloudConfig;


      if (value === null || typeof value.url !== 'string' || typeof value.model !== 'string' ||
        typeof value.credentialId !== 'string' || value.credentialId.length > 100) throw new Error('Invalid speech settings');


      if (value.url.length > 0) { speechTranscriptionUrl(value.url); validateSpeechModel(value.model); }


      this.config = value;
    } catch {
      throw new Error('语音配置读取失败，请重试；已有聊天模型配置不受影响');
    }
  }

  getConfig(): SpeechCloudConfig {
    return { url: this.config.url, model: this.config.model, credentialId: this.config.credentialId };
  }
  getEffectiveConfig(): SpeechCloudConfig { return this.getConfig(); }
  isSaving(): boolean { return this.saving; }

  getSharedKey(url: string): string {
    const profile = aiConfigService.getActiveProfile();


    if (profile === undefined || !matchesSpeechService(url, profile.baseUrl)) return '';
    return aiCredentialStore.getKey(profile.credentialId) ?? '';
  }

  async resolveKey(config: SpeechCloudConfig): Promise<string> {

    return config.credentialId.length > 0 ? this.getKey(config.credentialId) : this.getSharedKey(config.url);
  }

  async getKey(credentialId: string = this.config.credentialId): Promise<string> {


    if (this.secrets === undefined) throw new Error('语音设置尚未初始化');


    if (credentialId.length === 0) return '';
    try {
      const key: preferences.ValueType = await this.secrets.get(credentialId, '');
      return typeof key === 'string' ? key : '';
    } catch {
      throw new Error('语音密钥读取失败，请重试');
    }
  }

  async save(url: string, model: string, key: string): Promise<void> {
    const normalized: string = speechTranscriptionUrl(url);
    const cleanModel: string = validateSpeechModel(model);
    const cleanKey: string = key.trim();


    if (key.length > 2048 || /\s/.test(cleanKey) ||
      (cleanKey.length === 0 && this.getSharedKey(normalized).length === 0)) {
      throw new Error('请填写有效的语音识别密钥，或使用已配置聊天密钥的同一个服务地址');
    }


    if (this.secrets === undefined || this.saving) throw new Error('语音设置尚未就绪或正在保存');
    this.saving = true;
    const old: string = this.config.credentialId;
    const id: string = cleanKey.length === 0 ? '' :
      'speech-' + Date.now().toString() + '-' + Math.floor(Math.random() * 1000000000).toString();
    try {


      if (id.length > 0) { await this.secrets.put(id, cleanKey); await this.secrets.flush(); }
      const config: SpeechCloudConfig = { url: normalized, model: cleanModel, credentialId: id };
      await this.write(config);
      this.config = config;


      if (old.length > 0) { try { await this.secrets.delete(old); await this.secrets.flush(); } catch {} }
    } catch {


      if (id.length > 0) { try { await this.secrets.delete(id); await this.secrets.flush(); } catch {} }
      throw new Error('语音设置保存失败，请重试');
    } finally { this.saving = false; }
  }

  async clear(): Promise<void> {


    if (this.secrets === undefined || this.saving) throw new Error('语音设置尚未就绪或正在保存');
    this.saving = true;
    try {
      const old: string = this.config.credentialId;
      const blank: SpeechCloudConfig = { url: '', model: '', credentialId: '' };
      await this.write(blank); this.config = blank;


      if (old.length > 0) { try { await this.secrets.delete(old); await this.secrets.flush(); } catch {} }
    } finally { this.saving = false; }
  }

  private async write(config: SpeechCloudConfig): Promise<void> {
    try {
      const temp: string = this.path + '.tmp';
      const file: fs.File = await fs.open(temp, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
      const text: string = JSON.stringify(config);
      try { await fs.write(file.fd, text); await fs.fsync(file.fd); }
      finally { await fs.close(file); }


      if (await fs.readText(temp) !== text) throw new Error('Incomplete speech settings write');
      await fs.rename(temp, this.path);
    } catch {
      throw new Error('语音配置写入失败，请重试');
    }
  }
}

export const speechConfigStore: SpeechConfigStore = new SpeechConfigStore();
