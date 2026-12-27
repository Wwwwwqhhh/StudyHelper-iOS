import { common } from '@kit.AbilityKit';
import http from '@ohos.net.http';
import fs from '@ohos.file.fs';
import util from '@ohos.util';
import { currentPlatform } from './CurrentPlatform';
import { readSpeechOutputSettings, resolveSpeechOutput, SpeechOutputSettings,
  ResolvedSpeechOutputSettings } from './SpeechOutputSettings';
import { speechOutputAudioField, speechOutputBody, speechOutputDownloadUrl,
  speechOutputHeaders } from './SpeechOutputProtocol';

import { NativeVoiceOutput as HarmonyPlayer } from './HarmonyVoiceOutput';
import { NativeVoiceOutput as AndroidPlayer } from './AndroidVoiceChat';

function decodeSpeechOutputAudio(encoded: string, base64: boolean): ArrayBuffer {
  if (base64) {
    if (/^[A-Za-z0-9+/]+={0,2}$/.test(encoded) && encoded.length % 4 !== 1) {
      try { return new util.Base64Helper().decodeSync(encoded).buffer; } catch {}
    }
    throw new Error('朗读响应字段不是有效的 Base64 音频');
  }
  if (encoded.length % 2 !== 0 || !/^[0-9a-f]+$/i.test(encoded)) {
    throw new Error('朗读响应字段不是有效的十六进制音频');
  }
  const bytes: Uint8Array = new Uint8Array(encoded.length / 2);
  for (let i: number = 0; i < bytes.length; i++) bytes[i] = parseInt(encoded.slice(i * 2, i * 2 + 2), 16);
  return bytes.buffer;
}

export class CloudSpeechOutput {
  private context: common.Context;
  private player: HarmonyPlayer | AndroidPlayer | undefined;
  private request: http.HttpRequest | undefined;
  private revision: number = 0;
  private settings: ResolvedSpeechOutputSettings | undefined;

  constructor(context: common.Context) { this.context = context; }

  async prepare(draft?: SpeechOutputSettings): Promise<void> {
    const revision: number = this.revision;
    const settings = draft ?? await readSpeechOutputSettings(this.context);
    const resolved = await resolveSpeechOutput(this.context, settings);
    if (revision !== this.revision) return;
    this.settings = resolved;
    if (currentPlatform() === 'harmony') this.player = (await import('./HarmonyVoiceOutput')).speechOutput;
    else if (currentPlatform() === 'android') this.player = (await import('./AndroidVoiceChat')).speechOutput;
    else throw new Error('当前设备暂不支持语音播放');
  }

  private async downloadAudio(link: string, revision: number): Promise<ArrayBuffer> {
    const url: string = speechOutputDownloadUrl(link);
    const request: http.HttpRequest = http.createHttp();
    this.request = request;
    try {
      const response: http.HttpResponse = await request.request(url, {
        method: http.RequestMethod.GET, expectDataType: http.HttpDataType.ARRAY_BUFFER,
        usingCache: false, connectTimeout: 15000, readTimeout: 60000, maxLimit: 16 * 1024 * 1024
      });
      if (response.responseCode !== 200) throw new Error('音频下载失败（HTTP ' + response.responseCode.toString() + '）');
      if (!(response.result instanceof ArrayBuffer)) throw new Error('音频下载格式错误');
      return response.result;
    } catch (error) {
      if (revision !== this.revision) return new ArrayBuffer(0);
      const message: string = (error as Error).message;
      throw new Error(message?.startsWith('音频下载') ? message : '音频下载失败，请检查网络');
    } finally {
      if (this.request === request) { this.request = undefined; request.destroy(); }
    }
  }

  async speak(text: string, rate: number): Promise<string> {
    const revision: number = this.revision;
    const settings = this.settings;
    if (!settings || !this.player) throw new Error('云端朗读尚未就绪');
    const format = settings.request;
    const body: string = speechOutputBody(format.template, settings.model, settings.voice, text, rate);
    const jsonAudio: boolean = format.encoding !== 'binary';
    const request: http.HttpRequest = http.createHttp();
    this.request = request;
    let response: http.HttpResponse;
    try {
      response = await request.request(settings.url, {
        method: http.RequestMethod.POST,
        header: speechOutputHeaders(format, settings.key),
        extraData: body, expectDataType: jsonAudio ? http.HttpDataType.STRING : http.HttpDataType.ARRAY_BUFFER,
        usingCache: false,
        connectTimeout: 15000, readTimeout: 60000, maxLimit: 16 * 1024 * 1024
      });
    } catch {
      if (revision !== this.revision) return 'cancelled';
      throw new Error('无法连接朗读服务，请检查网络和接口地址');
    } finally {
      if (this.request === request) { this.request = undefined; request.destroy(); }
    }
    if (revision !== this.revision) return 'cancelled';
    console.info('VoiceChat synthesis HTTP status: ' + response.responseCode.toString());
    if (response.responseCode < 200 || response.responseCode >= 300) {
      throw new Error('云端朗读请求失败（HTTP ' + response.responseCode + '）');
    }
    let audio = response.result;
    if (jsonAudio) {
      if (typeof audio !== 'string') throw new Error('朗读服务未返回配置所需的 JSON');
      const value: string = speechOutputAudioField(audio, format.audioPath);
      audio = format.encoding === 'url' ? await this.downloadAudio(value, revision) :
        decodeSpeechOutputAudio(value, format.encoding === 'base64');
    }
    if (revision !== this.revision) return 'cancelled';
    if (!(audio instanceof ArrayBuffer) || audio.byteLength < 4) throw new Error('朗读服务未返回音频');
    const header: Uint8Array = new Uint8Array(audio, 0, 4);
    const wav: boolean = header[0] === 82 && header[1] === 73 && header[2] === 70 && header[3] === 70;
    const mp3: boolean = (header[0] === 73 && header[1] === 68 && header[2] === 51) ||
      (header[0] === 255 && (header[1] & 224) === 224);
    if (!wav && !mp3) throw new Error('请使用返回 MP3 或 WAV 音频的朗读接口');
    const path: string = this.context.cacheDir + '/voice-reply-' + Date.now().toString() + '-' +
      Math.floor(Math.random() * 1000000).toString() + (wav ? '.wav' : '.mp3');
    const file: fs.File = await fs.open(path, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
    try {
      try {
        if (await fs.write(file.fd, audio) !== audio.byteLength) throw new Error('朗读音频写入不完整');
      } finally { await fs.close(file); }
      if (revision !== this.revision) return 'cancelled';
      console.info('VoiceChat audio ready for playback');
      return await this.player.play(path);
    } finally {
      try { await fs.unlink(path); } catch {}
    }
  }

  async stop(): Promise<void> {
    this.revision++;
    this.settings = undefined;
    const request = this.request;
    this.request = undefined;
    request?.destroy();
    await this.player?.stop();
  }

  async dispose(): Promise<void> { await this.stop(); }
}
