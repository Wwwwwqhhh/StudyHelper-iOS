import preferences from '@ohos.data.preferences';
import { common } from '@kit.AbilityKit';
import { speechConfigStore } from './SpeechConfigStore';
import { matchesSpeechService, validateSpeechModel } from './SpeechProtocol';
import { normalizeSpeechOutputRequest, SpeechOutputRequestSettings, speechOutputBody } from './SpeechOutputProtocol';

export interface SpeechOutputSettings {
  url: string;
  model: string;
  key: string;
  voice: string;
  request?: SpeechOutputRequestSettings;
}

export interface ResolvedSpeechOutputSettings extends SpeechOutputSettings {
  request: SpeechOutputRequestSettings;
}

export function speechOutputUrl(value: string): string {
  const url: string = value.trim();
  if (url.length > 2048 || !/^https:\/\/[a-z0-9.-]+(?::\d{1,5})?(?:\/[^?#\s\\]*)?$/i.test(url)) {
    throw new Error('请填写完整的 HTTPS 朗读接口地址');
  }
  return url;
}

export async function readSpeechOutputSettings(context: common.Context): Promise<SpeechOutputSettings> {
  const store: preferences.Preferences = await preferences.getPreferences(context, 'speech-output-credentials');
  const value: preferences.ValueType = await store.get('settings', '');
  if (typeof value !== 'string' || !value) return { url: '', model: '', key: '', voice: '' };
  const settings: SpeechOutputSettings = JSON.parse(value) as SpeechOutputSettings;
  if (!settings || typeof settings.url !== 'string' || typeof settings.key !== 'string' ||
    typeof settings.model !== 'string' || typeof settings.voice !== 'string') throw new Error('请重新配置云端朗读');
  return settings;
}

export async function resolveSpeechOutput(context: common.Context,
  settings: SpeechOutputSettings): Promise<ResolvedSpeechOutputSettings> {
  const modelDraft: string = settings.model.trim();
  const model: string = modelDraft ? validateSpeechModel(modelDraft) : '';
  const url: string = speechOutputUrl(settings.url);
  const request: SpeechOutputRequestSettings = normalizeSpeechOutputRequest(settings.request);
  // Older standard audio settings used this default voice.
  const voice: string = settings.voice.trim() || (settings.request === undefined ? 'alloy' : '');
  if (voice.length > 100 || /[\r\n]/.test(voice)) throw new Error('请检查朗读音色');
  speechOutputBody(request.template, model, voice, '试听', 1);

  let key: string = request.auth === 'none' ? '' : settings.key.trim();
  if (request.auth !== 'none') {
    if (!key) {
      await speechConfigStore.initialize(context);
      const shared = speechConfigStore.getEffectiveConfig();
      if (shared.url.length === 0) key = speechConfigStore.getSharedKey(url);
      else if (matchesSpeechService(url, shared.url)) key = await speechConfigStore.resolveKey(shared);
    }
    if (!key || key.length > 2048 || /\s/.test(key)) throw new Error('请填写朗读服务的 API Key');
  }
  return { url, model, key, voice, request };
}

export async function saveSpeechOutputSettings(context: common.Context, settings: SpeechOutputSettings): Promise<void> {
  const resolved: ResolvedSpeechOutputSettings = await resolveSpeechOutput(context, settings);
  const saved: SpeechOutputSettings = {
    url: resolved.url, model: resolved.model, voice: resolved.voice, request: resolved.request,
    key: resolved.request.auth === 'none' ? '' : settings.key.trim()
  };
  const store: preferences.Preferences = await preferences.getPreferences(context, 'speech-output-credentials');
  await store.put('settings', JSON.stringify(saved));
  await store.flush();
}
