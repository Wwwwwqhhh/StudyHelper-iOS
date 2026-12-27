
import preferences from '@ohos.data.preferences';
import { common } from '@kit.AbilityKit';
import { SpeechMode } from '../models/SpeechModels';

const STORE: string = 'speech-recording-preferences';

export async function readDefaultSpeechMode(context: common.Context): Promise<SpeechMode> {
  try {
    const storage: preferences.Preferences = await preferences.getPreferences(context, STORE);
    const value: preferences.ValueType = await storage.get('defaultMode', 'system');
    return value === 'cloud' ? 'cloud' : 'system';
  } catch {
    throw new Error('默认语音模式读取失败，请重试');
  }
}

export async function saveDefaultSpeechMode(context: common.Context, mode: SpeechMode): Promise<void> {
  try {
    const storage: preferences.Preferences = await preferences.getPreferences(context, STORE);
    await storage.put('defaultMode', mode);
    await storage.flush();
  } catch {
    throw new Error('默认语音模式保存失败，请重试');
  }
}
