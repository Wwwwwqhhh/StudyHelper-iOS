import preferences from '@ohos.data.preferences';
import { common } from '@kit.AbilityKit';
import { AICredentialProvider, AICredentialWriter } from '../models/AIChatModels';


export class AICredentialStore implements AICredentialProvider, AICredentialWriter {
  private store: preferences.Preferences | undefined = undefined;
  private keys: Map<string, string> = new Map<string, string>();

  async initialize(context: common.Context, credentialId: string): Promise<void> {
    try {
      this.store = await preferences.getPreferences(context, 'ai-runtime-credentials');
      const stored: preferences.ValueType = await this.store.get(credentialId, '');
      if (typeof stored === 'string' && stored.trim().length > 0) {
        this.keys.set(credentialId, stored.trim());
      }
    } catch {
      this.keys.clear();
      this.store = undefined;
    }
  }

  getKey(credentialId: string): string | undefined {
    return this.keys.get(credentialId);
  }

  async clear(): Promise<boolean> {

    this.keys.clear();
    if (this.store === undefined) {
      return false;
    }
    try {
      await this.store.clear();
      await this.store.flush();
      return true;
    } catch {
      return false;
    }
  }

  async save(credentialId: string, key: string): Promise<boolean> {
    const clean: string = key.trim();
    if (this.store === undefined || credentialId.length === 0 ||
      clean.length === 0 || clean.length > 2048 || /\s/.test(clean)) {
      return false;
    }
    try {
      await this.store.put(credentialId, clean);
      await this.store.flush();

      this.keys.set(credentialId, clean);
      return true;
    } catch {
      return false;
    }
  }

  async remove(credentialId: string): Promise<void> {
    if (this.store === undefined) {
      return;
    }
    try {
      await this.store.delete(credentialId);
      await this.store.flush();
      this.keys.delete(credentialId);
    } catch {

    }
  }
}

export const aiCredentialStore: AICredentialStore = new AICredentialStore();
