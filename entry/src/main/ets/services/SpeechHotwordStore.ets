
import preferences from '@ohos.data.preferences';
import { common } from '@kit.AbilityKit';
import { normalizeSpeechHotwords, speechHotwordSettings, SpeechHotwordSettings } from './SpeechHotwords';

function decodeHotwords(raw: string): SpeechHotwordSettings {
  const parsed: SpeechHotwordSettings = JSON.parse(raw) as SpeechHotwordSettings;
  if (parsed === null || !Array.isArray(parsed.words) || !Array.isArray(parsed.courseWords)) return speechHotwordSettings();
  return {
    words: normalizeSpeechHotwords(parsed.words),
    courseWords: normalizeSpeechHotwords(parsed.courseWords)
  };
}

export async function readSpeechHotwords(context: common.Context): Promise<SpeechHotwordSettings> {
  try {
    const storage: preferences.Preferences = await preferences.getPreferences(context, 'speech-hotwords');
    const raw: preferences.ValueType = await storage.get('settings', '');
    return typeof raw === 'string' && raw.length > 0 ? decodeHotwords(raw) : speechHotwordSettings();
  } catch {
    return speechHotwordSettings();
  }
}

/** @throws {Error} Storage failures propagate to SpeechHotwordPanel so an unsuccessful save is reported. */
export async function saveSpeechHotwords(context: common.Context, settings: SpeechHotwordSettings): Promise<void> {
  const normalized: SpeechHotwordSettings = {
    words: normalizeSpeechHotwords(settings.words),
    courseWords: normalizeSpeechHotwords(settings.courseWords)
  };
  const storage: preferences.Preferences = await preferences.getPreferences(context, 'speech-hotwords');
  await storage.put('settings', JSON.stringify(normalized));
  await storage.flush();
}
