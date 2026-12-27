
import { StudyColors } from '../theme/StudyTheme';
import { currentPlatform } from '../services/CurrentPlatform';
import { speechConfigStore } from '../services/SpeechConfigStore';
import { getAIStorageContext } from '../services/AIStartupService';
import { SpeechCloudConfig, SpeechMode } from '../models/SpeechModels';
import { SpeechHotwordPanel } from './SpeechHotwordPanel';
import { LocalNarrationModelCard } from './LocalNarrationModelCard';
import { LocalSpeechModelCard } from './LocalSpeechModelCard';
import { readDefaultSpeechMode, saveDefaultSpeechMode } from '../services/SpeechRecordingPreferences';

@Component
export struct SpeechSettingsSheet {
  @Prop courseTitles: string[] = [];
  @State address: string = '';
  @State model: string = '';
  @State keyDraft: string = '';
  @State busy: boolean = true;
  @State loaded: boolean = false;
  @State error: string = '';
  @State notice: string = '';
  @State preferredMode: SpeechMode = 'system';
  @State modeLoaded: boolean = false;
  @State modeNotice: string = '';
  onClose: () => void = () => {};
  private alive: boolean = true;

  aboutToAppear(): void { this.alive = true; this.load(); }
  aboutToDisappear(): void { this.alive = false; this.keyDraft = ''; }
  private async load(): Promise<void> {
    this.busy = true; this.error = '';
    try {
      const context = this.getUIContext().getHostContext();


      if (context === undefined) throw new Error('无法获取应用上下文，请重试');
      const storageContext = getAIStorageContext(context);
      const mode: SpeechMode = await readDefaultSpeechMode(storageContext);


      if (this.alive) { this.preferredMode = mode; this.modeLoaded = true; }
      await speechConfigStore.initialize(storageContext);
      const config: SpeechCloudConfig = speechConfigStore.getEffectiveConfig();
      const key: string = await speechConfigStore.getKey();


      if (this.alive) {
        this.address = config.url; this.model = config.model; this.keyDraft = key; this.loaded = true;
      }
    } catch (error) { if (this.alive) this.error = (error as Error).message; }
    finally { if (this.alive) this.busy = false; }
  }
  private async selectMode(mode: SpeechMode): Promise<void> {


    if (!this.modeLoaded || this.busy || this.preferredMode === mode) return;
    const context = this.getUIContext().getHostContext();


    if (context === undefined) return;
    this.busy = true; this.modeNotice = '';
    try {
      await saveDefaultSpeechMode(getAIStorageContext(context), mode);


      if (this.alive) this.preferredMode = mode;
    } catch {


      if (this.alive) this.modeNotice = '默认识别方式保存失败，请重试';
    } finally {


      if (this.alive) this.busy = false;
    }
  }

  @Builder
  private modeOption(label: string, mode: SpeechMode, id: string) {
    Button(label, { type: ButtonType.Normal }).id(id).layoutWeight(1).height(42)
      .fontSize(14).fontColor(StudyColors.forest)
      .backgroundColor(this.preferredMode === mode ? StudyColors.lime : '#F4F6EF')
      .borderRadius(12).accessibilitySelected(this.preferredMode === mode)
      .enabled(this.modeLoaded && !this.busy).onClick(() => this.selectMode(mode))
  }
  private async save(clear: boolean): Promise<void> {


    if (this.busy || !this.loaded) return;
    this.busy = true; this.error = ''; this.notice = '';
    try {


      if (clear) await speechConfigStore.clear();
      else await speechConfigStore.save(this.address, this.model, this.keyDraft);
      const key: string = await speechConfigStore.getKey();


      if (this.alive) {
        const config: SpeechCloudConfig = speechConfigStore.getEffectiveConfig();
        this.address = config.url; this.model = config.model; this.keyDraft = key;
        this.notice = clear ? '已清除云端语音配置' : '云端语音配置已保存';
      }
    } catch (error) { if (this.alive) this.error = (error as Error).message; }
    finally { if (this.alive) this.busy = false; }
  }
  build() {
    Column({ space: 12 }) {
      Row({ space: 10 }) {
        Image($r('app.media.icon_settings')).width(40).height(40).padding(9)
          .borderRadius(13).backgroundColor(StudyColors.lime)
        Text('语音识别设置').fontSize(24).fontWeight(FontWeight.Bold).fontColor(StudyColors.ink).layoutWeight(1)
        Button('关闭', { type: ButtonType.Normal }).id('speech-settings-close')
          .height(42).fontSize(13).fontColor(StudyColors.forest).backgroundColor(StudyColors.surface)
          .border({ width: 1, color: StudyColors.line }).borderRadius(13).enabled(!this.busy)
          .onClick(() => { this.keyDraft = ''; this.onClose(); })
      }.width('100%').constraintSize({ maxWidth: 560 }).padding({ left: 20, right: 20, top: 18 })
      Scroll() {
        Column({ space: 12 }) {
          Column({ space: 10 }) {
            Text('默认识别方式').fontSize(17).fontWeight(FontWeight.Bold).fontColor(StudyColors.ink)
            Row({ space: 8 }) {
              this.modeOption('本地识别', 'system', 'speech-mode-system')
              this.modeOption('云端识别', 'cloud', 'speech-mode-cloud')
            }.width('100%')


            if (this.modeNotice.length > 0) Text(this.modeNotice).fontSize(12).fontColor('#864530')
          }.width('100%').alignItems(HorizontalAlign.Start).padding(14).borderRadius(19)
            .backgroundColor(StudyColors.surface).border({ width: 1, color: StudyColors.line })


          if (this.modeLoaded && this.preferredMode === 'system') {
            Column() {
              LocalSpeechModelCard()
            }.width('100%').padding(14).borderRadius(19).backgroundColor(StudyColors.surface)
              .border({ width: 1, color: StudyColors.line })
            Column() {
              LocalNarrationModelCard()
            }.width('100%').padding(14).borderRadius(19).backgroundColor(StudyColors.surface)
              .border({ width: 1, color: StudyColors.line })
            Column() {
              SpeechHotwordPanel({ courseTitles: this.courseTitles })
            }.width('100%').padding(14).borderRadius(19).backgroundColor(StudyColors.surface)
              .border({ width: 1, color: StudyColors.line })
          }


          if (this.modeLoaded && this.preferredMode === 'cloud') {
            Column({ space: 10 }) {
              Text('云端语音转写接口').fontSize(17).fontWeight(FontWeight.Bold).fontColor(StudyColors.ink)
              Text('请填写服务商提供的完整转写 URL。录音结束后会上传到此地址。')
                .fontSize(12).lineHeight(19).fontColor('#56675E')
              Text('接口地址').fontSize(13).fontWeight(FontWeight.Medium).fontColor(StudyColors.ink)
              TextInput({ text: this.address, placeholder: '完整转写接口地址' }).id('speech-cloud-url')
                .width('100%').height(44).borderRadius(11).backgroundColor('#F4F6EF')
                .fontSize(14).placeholderColor('#657166').fontColor(StudyColors.ink)
                .type(InputType.URL).maxLength(2048).enabled(this.loaded && !this.busy).onChange((value: string) => { this.address = value; })


              if (this.address.startsWith('http://')) {
                Text(currentPlatform() === 'ios' ?
                  'HTTP 为明文传输，iOS 可能阻止连接。请优先使用 HTTPS，连接局域网服务时请允许本地网络访问。' :
                  'HTTP 为明文传输，请仅在可信测试环境中使用。').fontSize(12).fontColor('#864530')
              }
              Text('模型名称').fontSize(13).fontWeight(FontWeight.Medium).fontColor(StudyColors.ink)
              TextInput({ text: this.model, placeholder: '服务商提供的转写模型名称' }).id('speech-cloud-model')
                .width('100%').height(44).borderRadius(11).backgroundColor('#F4F6EF')
                .fontSize(14).placeholderColor('#657166').fontColor(StudyColors.ink)
                .maxLength(200).enabled(this.loaded && !this.busy).onChange((value: string) => { this.model = value; })
              Text('API Key').fontSize(13).fontWeight(FontWeight.Medium).fontColor(StudyColors.ink)
              TextInput({ text: this.keyDraft, placeholder: '语音服务 API Key' }).id('speech-cloud-key')
                .width('100%').height(44).borderRadius(11).backgroundColor('#F4F6EF')
                .fontSize(14).placeholderColor('#657166').fontColor(StudyColors.ink)
                .type(InputType.Password).showPasswordIcon(false).maxLength(2048).enabled(this.loaded && !this.busy)
                .onChange((value: string) => { this.keyDraft = value; })
              Text(speechConfigStore.getSharedKey(this.address).length > 0 ?
                '填写独立密钥后将使用该密钥，留空则沿用当前聊天的 API Key。' :
                '当前地址没有可复用的聊天 API Key，请填写语音服务的密钥。')
                .fontSize(12).lineHeight(19).fontColor('#56675E')


              if (this.error.length > 0) {
                Text(this.error).id('speech-settings-error').width('100%').padding(9).borderRadius(10)
                  .fontColor('#864530').backgroundColor('#FAEBE1').fontSize(13)
              }


              if (this.notice.length > 0) Text(this.notice).fontColor(StudyColors.forest).fontSize(13)


              if (!this.loaded && !this.busy) Button('重试读取').onClick(() => this.load())


              Button(this.busy ? '处理中…' : '保存云端配置', { type: ButtonType.Normal })
                .id('speech-settings-save').width('100%').height(45).borderRadius(13)
                .fontSize(15).fontColor(Color.White).backgroundColor(StudyColors.forest)
                .enabled(this.loaded && !this.busy).onClick(() => this.save(false))


              Button('清除云端转写配置', { type: ButtonType.Normal }).id('speech-settings-clear')
                .width('100%').height(42).fontSize(13).fontColor(StudyColors.forest)
                .backgroundColor(Color.Transparent).border({ width: 1, color: StudyColors.line }).borderRadius(13)
                .enabled(this.loaded && !this.busy).onClick(() => this.save(true))
            }.width('100%').alignItems(HorizontalAlign.Start).padding(14).borderRadius(19)
              .backgroundColor(StudyColors.surface).border({ width: 1, color: StudyColors.line })
          }
          if (!this.modeLoaded && !this.busy) {
            Text(this.error).fontSize(13).fontColor('#864530')
            Button('重试读取', { type: ButtonType.Normal }).onClick(() => this.load())
          }
        }.width('100%').constraintSize({ maxWidth: 560 }).padding({ left: 20, right: 20, top: 2, bottom: 22 })
      }.id('speech-settings-scroll').align(Alignment.Top).width('100%').layoutWeight(1).scrollBar(BarState.Off)
    }.width('100%').height('100%').backgroundColor(StudyColors.paper)
  }
}
