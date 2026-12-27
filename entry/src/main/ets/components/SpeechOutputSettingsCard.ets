import { StudyColors } from '../theme/StudyTheme';
import { getAIStorageContext } from '../services/AIStartupService';
import { readSpeechOutputSettings, saveSpeechOutputSettings, SpeechOutputSettings } from '../services/SpeechOutputSettings';
import { DEFAULT_SPEECH_OUTPUT_TEMPLATE, normalizeSpeechOutputRequest, SpeechOutputAuth,
  SpeechOutputEncoding, SpeechOutputRequestSettings } from '../services/SpeechOutputProtocol';
import { CloudSpeechOutput } from '../services/CloudSpeechOutput';
import { VOICE_CHAT_RATE } from '../services/TextToSpeechService';
import { registerSpeechCancellation } from '../services/SpeechLifecycle';

@Component
export struct SpeechOutputSettingsCard {
  @State private url: string = '';
  @State private keyDraft: string = '';
  @State private model: string = '';
  @State private voice: string = '';
  @State private showRequest: boolean = false;
  @State private auth: SpeechOutputAuth = 'bearer';
  @State private keyHeader: string = '';
  @State private template: string = DEFAULT_SPEECH_OUTPUT_TEMPLATE;
  @State private encoding: SpeechOutputEncoding = 'binary';
  @State private audioPath: string = '';
  private readonly authValues: SpeechOutputAuth[] = ['bearer', 'header', 'none'];
  private readonly authOptions: SelectOption[] = [
    { value: 'Bearer Token' }, { value: '自定义请求头' }, { value: '无需密钥' }
  ];
  private readonly encodingValues: SpeechOutputEncoding[] = ['binary', 'base64', 'hex', 'url'];
  private readonly encodingOptions: SelectOption[] = [
    { value: '响应体直接返回音频' }, { value: 'JSON 字段中的 Base64' },
    { value: 'JSON 字段中的十六进制数据' }, { value: 'JSON 字段中的下载链接' }
  ];
  @State private busy: boolean = true;
  @State private notice: string = '';
  @State private previewing: boolean = false;
  private preview: CloudSpeechOutput | undefined;
  private unregister: (() => void) | undefined;
  private alive: boolean = true;

  aboutToAppear(): void { this.alive = true; this.load(); }
  aboutToDisappear(): void { this.alive = false; this.keyDraft = ''; this.stopPreview(); }

  private stopPreview(): void {
    const preview = this.preview;
    this.preview = undefined;
    this.unregister?.();
    this.unregister = undefined;
    this.previewing = false;
    if (preview) preview.stop().catch(() => {});
  }

  private draft(): SpeechOutputSettings {
    return {
      url: this.url, model: this.model, key: this.keyDraft, voice: this.voice,
      request: { auth: this.auth, keyHeader: this.keyHeader, template: this.template,
        encoding: this.encoding, audioPath: this.audioPath }
    };
  }

  private async playPreview(): Promise<void> {
    if (this.busy) return;
    if (this.previewing) { this.stopPreview(); this.notice = '试听已停止'; return; }
    const context = this.getUIContext().getHostContext();
    if (!context) return;
    const preview = new CloudSpeechOutput(getAIStorageContext(context));
    this.preview = preview;
    this.previewing = true;
    this.unregister = registerSpeechCancellation(() => this.stopPreview());
    this.notice = '正在合成试听语音…';
    try {
      await preview.prepare(this.draft());
      if (this.preview !== preview) return;
      const result = await preview.speak('你好，我是课间学伴。', VOICE_CHAT_RATE);
      if (this.preview === preview) this.notice = result === 'completed' ? '试听播放完成' : '试听已停止';
    } catch (error) {
      if (this.preview === preview) this.notice = (error as Error).message || '试听失败，请检查朗读设置';
    } finally {
      if (this.preview === preview) this.stopPreview();
    }
  }

  private async load(): Promise<void> {
    try {
      const context = this.getUIContext().getHostContext();
      if (!context) throw new Error();
      const value = await readSpeechOutputSettings(getAIStorageContext(context));
      if (!this.alive) return;
      this.url = value.url;
      this.keyDraft = value.key;
      this.model = value.model;
      this.voice = value.voice || (value.request === undefined && value.url ? 'alloy' : '');
      const request: SpeechOutputRequestSettings = normalizeSpeechOutputRequest(value.request);
      this.auth = request.auth;
      this.keyHeader = request.keyHeader;
      this.template = request.template;
      this.encoding = request.encoding;
      this.audioPath = request.audioPath;
    } catch {
      this.notice = '读取朗读设置失败，请重新填写';
    } finally { this.busy = false; }
  }

  private async save(): Promise<void> {
    if (this.busy) return;
    this.busy = true;
    try {
      const context = this.getUIContext().getHostContext();
      if (!context) throw new Error('无法获取应用配置');
      await saveSpeechOutputSettings(getAIStorageContext(context), this.draft());
      if (this.auth === 'none') this.keyDraft = '';
      this.notice = '朗读设置已保存';
    } catch (error) { this.notice = (error as Error).message || '保存失败，请重试'; }
    finally { this.busy = false; }
  }

  build() {
    Column({ space: 10 }) {
      Text('语音聊天 · 云端朗读').fontSize(17).fontWeight(FontWeight.Bold).fontColor(StudyColors.ink)
      Text('本地识别和云端识别的语音聊天共用这份朗读设置。请按服务商文档填写请求和响应配置。试听使用当前填写的配置。')
        .fontSize(12).lineHeight(19).fontColor('#56675E')
      TextInput({ text: this.url, placeholder: '完整 HTTPS 朗读接口地址' })
        .id('speech-output-url').height(44).fontSize(14).backgroundColor('#F4F6EF').borderRadius(11)
        .maxLength(2048).enabled(!this.busy && !this.previewing).onChange((value: string) => { this.url = value; this.notice = ''; })
      if (this.auth !== 'none') {
        TextInput({ text: this.keyDraft, placeholder: 'API Key，留空沿用同源密钥' })
          .id('speech-output-key').height(44).fontSize(14).backgroundColor('#F4F6EF').borderRadius(11)
          .type(InputType.Password).showPasswordIcon(false).maxLength(2048).enabled(!this.busy && !this.previewing)
          .onChange((value: string) => { this.keyDraft = value; this.notice = ''; })
      }
      TextInput({ text: this.model, placeholder: '模型 ID（按接口要求填写）' })
        .id('speech-output-model').height(44).fontSize(14).backgroundColor('#F4F6EF').borderRadius(11)
        .maxLength(200).enabled(!this.busy && !this.previewing).onChange((value: string) => { this.model = value; this.notice = ''; })
      TextInput({ text: this.voice, placeholder: '音色 ID（按接口要求填写）' })
        .id('speech-output-voice').height(44).fontSize(14).backgroundColor('#F4F6EF').borderRadius(11)
        .maxLength(100).enabled(!this.busy && !this.previewing).onChange((value: string) => { this.voice = value; this.notice = ''; })
      Button(this.showRequest ? '▾ 请求与响应配置' : '▸ 请求与响应配置', { type: ButtonType.Normal })
        .id('speech-output-request-settings').width('100%').height(42).borderRadius(11).fontSize(14)
        .backgroundColor('#F4F6EF').fontColor(StudyColors.forest)
        .onClick(() => { this.showRequest = !this.showRequest; })
      if (this.showRequest) {
        Column({ space: 8 }) {
          Text('鉴权方式').fontSize(13).fontColor(StudyColors.ink)
          Select(this.authOptions).id('speech-output-auth').width('100%').height(43)
            .selected(this.authValues.indexOf(this.auth)).value(this.authOptions[this.authValues.indexOf(this.auth)].value)
            .fontColor(StudyColors.forest).backgroundColor('#F4F6EF').borderRadius(11)
            .optionWidth(OptionWidthMode.FIT_TRIGGER).enabled(!this.busy && !this.previewing)
            .onSelect((index: number) => { this.auth = this.authValues[index]; this.notice = ''; })
          if (this.auth === 'header') {
            TextInput({ text: this.keyHeader, placeholder: '密钥请求头名称，例如 x-api-key' })
              .id('speech-output-key-header').height(43).fontSize(13).backgroundColor('#F4F6EF').borderRadius(11)
              .maxLength(80).enabled(!this.busy && !this.previewing)
              .onChange((value: string) => { this.keyHeader = value; this.notice = ''; })
          }
          Text('请求 JSON').fontSize(13).fontColor(StudyColors.ink)
          TextArea({ text: this.template, placeholder: '填写接口的 JSON 请求模板' })
            .id('speech-output-template').width('100%').height(130).fontSize(13)
            .backgroundColor('#F4F6EF').borderRadius(11).maxLength(16000).enabled(!this.busy && !this.previewing)
            .onChange((value: string) => { this.template = value; this.notice = ''; })
          Text('变量可用 {{text}}、{{model}}、{{voice}} 和 {{rate}}。变量须作为完整的 JSON 值并用双引号包裹。')
            .fontSize(12).lineHeight(18).fontColor('#56675E')
          Text('响应中的音频').fontSize(13).fontColor(StudyColors.ink)
          Select(this.encodingOptions).id('speech-output-encoding').width('100%').height(43)
            .selected(this.encodingValues.indexOf(this.encoding))
            .value(this.encodingOptions[this.encodingValues.indexOf(this.encoding)].value)
            .fontColor(StudyColors.forest).backgroundColor('#F4F6EF').borderRadius(11)
            .optionWidth(OptionWidthMode.FIT_TRIGGER).enabled(!this.busy && !this.previewing)
            .onSelect((index: number) => { this.encoding = this.encodingValues[index]; this.notice = ''; })
          if (this.encoding !== 'binary') {
            TextInput({ text: this.audioPath, placeholder: '音频字段路径，例如 data.audio' })
              .id('speech-output-audio-path').height(43).fontSize(13).backgroundColor('#F4F6EF').borderRadius(11)
              .maxLength(200).enabled(!this.busy && !this.previewing)
              .onChange((value: string) => { this.audioPath = value; this.notice = ''; })
          }
        }.width('100%').alignItems(HorizontalAlign.Start)
      }
      if (this.notice.length > 0) Text(this.notice).fontSize(13).fontColor(StudyColors.forest)
      Row({ space: 8 }) {
        Button(this.previewing ? '停止试听' : '试听', { type: ButtonType.Normal }).id('speech-output-preview')
          .layoutWeight(1).height(45).borderRadius(13).fontSize(15).fontColor(StudyColors.forest)
          .backgroundColor(StudyColors.lime).enabled(!this.busy).onClick(() => this.playPreview())
        Button(this.busy ? '处理中…' : '保存朗读设置', { type: ButtonType.Normal }).id('speech-output-save')
          .layoutWeight(2).height(45).borderRadius(13).fontSize(15).fontColor(Color.White)
          .backgroundColor(StudyColors.forest).enabled(!this.busy && !this.previewing).onClick(() => this.save())
      }.width('100%')
    }.width('100%').alignItems(HorizontalAlign.Start).padding(14).borderRadius(19)
      .backgroundColor(StudyColors.surface).border({ width: 1, color: StudyColors.line })
  }
}
