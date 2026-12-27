export type SpeechOutputAuth = 'bearer' | 'header' | 'none';
export type SpeechOutputEncoding = 'binary' | 'base64' | 'hex' | 'url';

export interface SpeechOutputRequestSettings {
  auth: SpeechOutputAuth;
  keyHeader: string;
  template: string;
  encoding: SpeechOutputEncoding;
  audioPath: string;
}

export const DEFAULT_SPEECH_OUTPUT_TEMPLATE: string = '{\n' +
  '  "model": "{{model}}",\n  "input": "{{text}}",\n  "voice": "{{voice}}",\n' +
  '  "speed": "{{rate}}",\n  "response_format": "mp3"\n}';

export function normalizeSpeechOutputRequest(value?: SpeechOutputRequestSettings): SpeechOutputRequestSettings {
  if (value === undefined) {
    return { auth: 'bearer', keyHeader: '', template: DEFAULT_SPEECH_OUTPUT_TEMPLATE, encoding: 'binary', audioPath: '' };
  }
  if (!value || typeof value.keyHeader !== 'string' || typeof value.template !== 'string' ||
    typeof value.audioPath !== 'string' || !['bearer', 'header', 'none'].includes(value.auth) ||
    !['binary', 'base64', 'hex', 'url'].includes(value.encoding)) {
    throw new Error('请检查朗读请求与响应配置');
  }
  const keyHeader: string = value.auth === 'header' ? value.keyHeader.trim() : '';
  if (value.auth === 'header' && (!/^[A-Za-z0-9][A-Za-z0-9-]{0,79}$/.test(keyHeader) ||
    ['content-type', 'content-length', 'host', 'connection', 'transfer-encoding', 'cookie', 'proxy-authorization']
      .includes(keyHeader.toLowerCase()))) {
    throw new Error('请填写有效的密钥请求头名称');
  }
  const audioPath: string = value.encoding === 'binary' ? '' : value.audioPath.trim();
  if (value.encoding !== 'binary' && (audioPath.length > 200 ||
    !/^[A-Za-z0-9_-]+(?:\.[A-Za-z0-9_-]+|\[\d+\])*$/.test(audioPath))) {
    throw new Error('请填写有效的音频字段路径，例如 data.audio 或 choices[0].message.audio.data');
  }
  return { auth: value.auth, keyHeader, template: value.template.trim(), encoding: value.encoding, audioPath };
}

export function speechOutputBody(template: string, model: string, voice: string, text: string, rate: number): string {
  if (template.length === 0 || template.length > 16000) throw new Error('请填写请求 JSON，长度不能超过 16000 字符');
  let parsed: Object;
  try { parsed = JSON.parse(template) as Object; }
  catch { throw new Error('请求模板必须是有效的 JSON'); }
  if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) throw new Error('请求 JSON 必须是对象');

  let hasText: boolean = false;
  const body: string = template.replace(/"(?:[^"\\]|\\.)*"/g, (literal: string, offset: number): string => {
    if (!literal.includes('{{')) return literal;
    const token: RegExpMatchArray | null = literal.match(/^"\{\{(text|model|voice|rate)\}\}"$/);
    if (!token || /^\s*:/.test(template.slice(offset + literal.length))) {
      throw new Error('请求变量须作为完整的 JSON 值，例如 "input": "{{text}}"');
    }
    switch (token[1]) {
      case 'text':
        hasText = true;
        return JSON.stringify(text);
      case 'model':
        if (!model) throw new Error('请求 JSON 使用了 {{model}}，请填写模型 ID');
        return JSON.stringify(model);
      case 'voice':
        if (!voice) throw new Error('请求 JSON 使用了 {{voice}}，请填写音色 ID');
        return JSON.stringify(voice);
      default:
        if (!Number.isFinite(rate)) throw new Error('朗读语速无效');
        return JSON.stringify(rate);
    }
  });
  if (!hasText) throw new Error('请求 JSON 必须包含 "{{text}}"，用于传入朗读文本');
  return body;
}

export function speechOutputHeaders(request: SpeechOutputRequestSettings, key: string): Record<string, string> {
  const headers: Record<string, string> = { 'Content-Type': 'application/json' };
  if (request.auth === 'bearer') headers['Authorization'] = 'Bearer ' + key;
  else if (request.auth === 'header') headers[request.keyHeader] = key;
  return headers;
}

export function speechOutputAudioField(body: string, path: string): string {
  let value: Object | undefined;
  try { value = JSON.parse(body) as Object; }
  catch { throw new Error('朗读服务未返回有效的 JSON'); }
  const segments: string[] = path.replace(/\[(\d+)\]/g, '.$1').split('.');
  for (const segment of segments) {
    if (!value || typeof value !== 'object') { value = undefined; break; }
    if (Array.isArray(value)) {
      const index: number = Number(segment);
      if (!/^\d+$/.test(segment) || index >= value.length) { value = undefined; break; }
      value = (value as Object[])[index];
    } else {
      if (!Object.keys(value).includes(segment)) { value = undefined; break; }
      value = (value as Record<string, Object>)[segment];
    }
  }
  if (typeof value !== 'string' || value.length === 0) {
    throw new Error('未在配置的响应字段中找到音频数据，请检查字段路径和模型参数');
  }
  return value;
}

export function speechOutputDownloadUrl(link: string): string {
  const url: string = link.trim().replace(/^http:\/\//i, 'https://');
  if (url.length > 8192 || !/^https:\/\/[a-z0-9.-]+(?::\d{1,5})?(?:\/[^\s\\#]*|\?[^\s\\#]+)?$/i.test(url)) {
    throw new Error('朗读服务返回的音频下载链接无效');
  }
  return url;
}
