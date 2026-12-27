import http from '@ohos.net.http';
import util from '@ohos.util';
import { SpeechCloudClient, SpeechCloudConfig } from '../models/SpeechModels';
import { isChatAudioSpeechEndpoint, qwenSpeechBody, speechMultipart, speechResponse, speechTranscriptionUrl } from './SpeechProtocol';

export class SpeechCloudTransport implements SpeechCloudClient {
  private active: http.HttpRequest | undefined = undefined;

  cancel(): void {
    const client: http.HttpRequest | undefined = this.active;
    this.active = undefined;
    if (client !== undefined) client.destroy();
  }

  async transcribe(config: SpeechCloudConfig, key: string, wav: ArrayBuffer): Promise<string> {
    if (this.active !== undefined) throw new Error('语音转写正在进行中');
    if (key.trim().length === 0 || /\s/.test(key)) throw new Error('请先在语音设置中填写有效密钥');
    const url: string = speechTranscriptionUrl(config.url);
    const chatAudio: boolean = isChatAudioSpeechEndpoint(url);
    const route: string = chatAudio ? '/chat/completions' :
      (/\/audio\/transcriptions\/*$/.test(url) ? '/audio/transcriptions' :
        (/\/tools\/asr\/*$/.test(url) ? '/tools/asr' : 'custom'));

    const boundary: string = 'StudyHelperSpeech-' + Date.now().toString() + '-' + Math.floor(Math.random() * 1000000).toString();
    const body: ArrayBuffer | string = chatAudio ?
      qwenSpeechBody(config.model, new util.Base64Helper().encodeToStringSync(new Uint8Array(wav))) :
      speechMultipart(config, wav, boundary);
    const client: http.HttpRequest = http.createHttp();
    this.active = client;
    try {
      const response: http.HttpResponse = await client.request(url, {
        method: http.RequestMethod.POST, header: {
          'Content-Type': chatAudio ? 'application/json' : 'multipart/form-data; boundary=' + boundary,
          'Authorization': 'Bearer ' + key.trim()
        }, extraData: body, expectDataType: http.HttpDataType.STRING, usingCache: false,
        connectTimeout: 15000, readTimeout: 60000, maxLimit: 65536
      });
      if (this.active !== client) throw new Error('语音转写已取消');
      if (response.responseCode === 401 || response.responseCode === 403 || response.responseCode === 404) {
        const keySource: string = config.credentialId.length > 0 ? 'speech' : 'chat';
        console.warn('SpeechCloud transcription HTTP ' + response.responseCode.toString() +
          ' route=' + route + ' keySource=' + keySource);
      }
      if (typeof response.result !== 'string') throw new Error('云端未返回文本格式的转写结果');
      return speechResponse(response.responseCode, response.result, chatAudio, route);
    } catch (error) {

      if (this.active !== client) throw new Error('语音转写已取消');
      const message: string = (error as Error).message;
      if (/^(云端|未识别|转写文字)/.test(message)) throw error as Error;
      throw new Error('云端语音连接失败或超时，请检查网络与接口设置后手动重试');
    } finally {
      if (this.active === client) { this.active = undefined; client.destroy(); }
    }
  }
}
