import { SpeechCloudConfig } from '../models/SpeechModels';


export const SPEECH_MAX_PCM_BYTES: number = 16000 * 2 * 30;
export function isChatAudioSpeechEndpoint(endpoint: string): boolean {
  return /\/chat\/completions\/*$/.test(endpoint);
}

export function speechTranscriptionUrl(value: string): string {
  const url: string = value.trim();
  if (!/^https?:\/\/[^/?#\s@\\]+(?:\/[^?#\s\\]*)?$/.test(url) || url.length > 2048) {
    throw new Error('请填写完整的 HTTP/HTTPS 转写接口地址，地址中不要包含密钥或查询参数');
  }
  return url;
}

function speechServiceOrigin(address: string): string {
  const match: RegExpMatchArray | null =
    address.trim().match(/^(https?):\/\/(\[[0-9a-f:.]+\]|[a-z0-9.-]+)(?::(\d{1,5}))?(?:[/?#]|$)/i);


  if (match === null) return '';
  const scheme: string = match[1].toLowerCase();
  const port: number = match[3] === undefined ? (scheme === 'https' ? 443 : 80) : Number(match[3]);
  return scheme + '://' + match[2].toLowerCase() + ':' + port.toString();
}

export function matchesSpeechService(address: string, chatAddress: string): boolean {

  const origin: string = speechServiceOrigin(address);
  return origin.length > 0 && origin === speechServiceOrigin(chatAddress);
}

export function validateSpeechModel(model: string): string {
  const clean: string = model.trim();


  if (clean.length === 0 || clean.length > 200 || /[\r\n\u0000"]/.test(clean)) {
    throw new Error('请填写有效的语音转写模型名称');
  }
  return clean;
}

export function utf8(text: string): Uint8Array {
  const encoded: string = encodeURIComponent(text);
  const values: number[] = [];
  for (let i: number = 0; i < encoded.length; i++) {
    // 分支含义：UTF-8 编码遇到百分号字节。
    // 处理约定：按编码后的字节取值，并跳过已消费两位。
    if (encoded[i] === '%') { values.push(parseInt(encoded.slice(i + 1, i + 3), 16)); i += 2; }
    else values.push(encoded.charCodeAt(i));
  }
  return new Uint8Array(values);
}

export function speechWav(chunks: ArrayBuffer[]): ArrayBuffer {
  // 将原始 PCM 封装为带 44 字节标准文件头的 WAV，多字节数值按小端写入。
  const length: number = chunks.reduce((sum: number, chunk: ArrayBuffer) => sum + chunk.byteLength, 0);
  // 分支含义：PCM 太短、过大或不是完整双字节采样。
  // 处理约定：拒绝生成 WAV，不把损坏录音交给服务。
  if (length < 2 || length > SPEECH_MAX_PCM_BYTES || length % 2 !== 0) {
    throw new Error('没有有效录音，或录音已超过 30 秒限制，请重新录音');
  }
  const result: ArrayBuffer = new ArrayBuffer(44 + length);
  const bytes: Uint8Array = new Uint8Array(result);
  const header: DataView = new DataView(result);
  bytes.set(utf8('RIFF'), 0); header.setUint32(4, 36 + length, true);
  bytes.set(utf8('WAVEfmt '), 8); header.setUint32(16, 16, true);
  header.setUint16(20, 1, true); header.setUint16(22, 1, true);
  header.setUint32(24, 16000, true); header.setUint32(28, 32000, true);
  header.setUint16(32, 2, true); header.setUint16(34, 16, true);
  bytes.set(utf8('data'), 36); header.setUint32(40, length, true);
  let offset: number = 44;
  for (const chunk of chunks) { bytes.set(new Uint8Array(chunk), offset); offset += chunk.byteLength; }
  return result;
}

export function speechMultipart(config: SpeechCloudConfig, wav: ArrayBuffer, boundary: string): ArrayBuffer {
  // 使用固定字段构造兼容转写请求，并限制边界字符，避免换行破坏 multipart 结构。
  // 分支含义：多段表单边界不符合受控字符范围。
  // 处理约定：停止封装，避免边界注入破坏请求结构。
  if (!/^[A-Za-z0-9-]{1,100}$/.test(boundary)) throw new Error('Invalid multipart boundary');
  // 分支含义：WAV 文件体积超出合法范围。
  // 处理约定：拒绝上传，头信息本身不算有效录音。
  if (wav.byteLength < 46 || wav.byteLength > SPEECH_MAX_PCM_BYTES + 44) throw new Error('Invalid recording');
  const fileHeader: string = '--' + boundary +
    '\r\nContent-Disposition: form-data; name="file"; filename="speech.wav"\r\nContent-Type: audio/wav\r\n\r\n';
  // /tools/asr 由接口选择转写模型，表单只接受录音文件。
  const fileOnly: boolean = config.url.trim().replace(/\/+$/, '').endsWith('/tools/asr');
  const prefix: Uint8Array = utf8(fileOnly ? fileHeader :
    '--' + boundary + '\r\nContent-Disposition: form-data; name="model"\r\n\r\n' + validateSpeechModel(config.model) +
    '\r\n--' + boundary + '\r\nContent-Disposition: form-data; name="response_format"\r\n\r\njson\r\n' + fileHeader);
  const suffix: Uint8Array = utf8('\r\n--' + boundary + '--\r\n');
  const body: Uint8Array = new Uint8Array(prefix.length + wav.byteLength + suffix.length);
  body.set(prefix); body.set(new Uint8Array(wav), prefix.length); body.set(suffix, prefix.length + wav.byteLength);
  return body.buffer;
}

interface QwenAudioData { data: string; }
interface QwenAudioPart { type: string; input_audio: QwenAudioData; }
interface QwenAudioMessage { role: string; content: QwenAudioPart[]; }
interface QwenSpeechRequest { model: string; messages: QwenAudioMessage[]; stream: boolean; }
interface QwenSpeechMessage { content?: string; }
interface QwenSpeechChoice { message?: QwenSpeechMessage; }
interface TranscriptionResponse { text?: string; choices?: QwenSpeechChoice[]; }

export function qwenSpeechBody(model: string, base64Wav: string): string {
  const request: QwenSpeechRequest = {
    model: validateSpeechModel(model),
    messages: [{ role: 'user', content: [{ type: 'input_audio', input_audio: { data: 'data:audio/wav;base64,' + base64Wav } }] }],
    stream: false
  };
  return JSON.stringify(request);
}

interface SpeechServiceError { code?: string; type?: string; }
interface SpeechServiceErrorEnvelope { code?: string; error?: SpeechServiceError; }

function speechNotFoundMessage(body: string, route: string): string {
  let code: string = '';
  if (body.length <= 65536) {
    try {
      const value: SpeechServiceErrorEnvelope = JSON.parse(body) as SpeechServiceErrorEnvelope;
      const nested: SpeechServiceError | undefined = value?.error;
      const candidate = nested?.code ?? value?.code ?? nested?.type;
      if (typeof candidate === 'string') code = candidate.toLowerCase().replace(/[_-]/g, '');
    } catch { /* A gateway may return HTML or an empty body. */ }
  }
  if (code === 'modelnotfound' || code === 'modelnotsupported') {
    return '云端语音模型不可用（HTTP 404），请检查转写模型名称及服务权限';
  }
  if (code === 'workspacenotfound') {
    return '云端语音工作空间不存在（HTTP 404），请检查接口地址中的工作空间';
  }
  if (route === 'custom') return '云端语音服务返回 HTTP 404，请核对完整的自定义转写地址与模型名称';
  if (route === '/tools/asr') return '云端语音服务返回 HTTP 404，请检查服务是否提供该 /tools/asr 接口及账号权限';
  return '云端语音服务返回 HTTP 404，请核对转写接口 ' + route + ' 与模型名称';
}

export function speechResponse(status: number, body: string, qwen: boolean = false, route: string = ''): string {
  // 分支含义：云端返回认证或访问拒绝。
  // 处理约定：使用本地说明，不回显服务端敏感正文。
  if (status === 401 || status === 403) {
    throw new Error('云端语音鉴权失败（HTTP ' + status.toString() + '），请检查语音设置中的密钥与权限');
  }
  // 分支含义：云端限流或额度不足。
  // 处理约定：提示稍后手动重试，不自动改用其他服务。
  if (status === 404) {
    throw new Error(speechNotFoundMessage(body, route || (qwen ? '/chat/completions' : '/audio/transcriptions')));
  }
  if (status === 429) throw new Error('云端语音服务限流或额度不足，请稍后手动重试');
  // 分支含义：其余 HTTP 状态不成功。
  // 处理约定：反馈请求失败并保留状态类别，不解析成转写文字。
  if (status < 200 || status >= 300) throw new Error('云端语音服务请求失败（HTTP ' + status.toString() + '），请检查地址与模型');
  // 分支含义：响应正文超过允许体积。
  // 处理约定：解析前拒绝，避免不受限服务端内容。
  if (body.length > 65536) throw new Error('云端语音返回内容过长');
  let value: TranscriptionResponse;
  try { value = JSON.parse(body) as TranscriptionResponse; } catch { throw new Error('云端未返回有效的 JSON 转写结果'); }
  const choice: QwenSpeechChoice | undefined = Array.isArray(value?.choices) ? value.choices[0] : undefined;
  const text: string | undefined = qwen ? choice?.message?.content : value?.text;
  // 分支含义：响应没有非空文字。
  // 处理约定：报告未识别，不触发空的成功追加。
  if (typeof text !== 'string' || text.trim().length === 0) throw new Error('未识别到文字，请重新录音');
  // 分支含义：最终转写超过文字上限。
  // 处理约定：要求缩短录音，不截断后假报完整成功。
  if (text.length > 4000) throw new Error('转写文字超过 4000 字限制，请缩短录音');
  return text.trim();
}

export function replaceSpeechSelection(text: string, start: number, end: number, word: string): string {
  const from: number = Math.min(start, end);
  const to: number = Math.max(start, end);
  // 分支含义：选区索引无效、为空或越界。
  // 处理约定：要求用户重新选择，不能替换草稿其他部分。
  if (!Number.isInteger(from) || !Number.isInteger(to) || from < 0 || to > text.length || from === to) {
    throw new Error('请先在识别结果中选中要替换的文字');
  }
  const result: string = text.slice(0, from) + word + text.slice(to);
  // 分支含义：热词替换后的结果过长。
  // 处理约定：保留原文，让用户先精简再操作。
  if (result.length > 4000) throw new Error('替换后超过 4000 字，请先精简识别结果');
  return result;
}

export function appendSpeechDraft(draft: string, result: string): string {
  const text: string = result.trim();
  // 分支含义：待追加识别文字只有空白。
  // 处理约定：拒绝追加，不在原草稿后制造无意义空行。
  if (text.length === 0) throw new Error('请先识别或填写文字');
  const combined: string = draft.length > 0 ? draft + '\n' + text : text;
  // 分支含义：与现有草稿合并后超过输入区容量。
  // 处理约定：保留两份可编辑内容，不自动覆盖或截断原输入。
  if (combined.length > 300) throw new Error('合并后超过输入框 300 字限制，请精简识别文字或原草稿后再填入');
  return combined;
}
