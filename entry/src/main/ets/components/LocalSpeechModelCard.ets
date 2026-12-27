
import { StudyColors } from '../theme/StudyTheme';
import { getAIStorageContext } from '../services/AIStartupService';
import { localSpeechModelStore, LocalSpeechDownloadState } from '../services/LocalSpeechModelStore';
import { LOCAL_SPEECH_BYTES } from '../services/LocalSpeechModel';
import { IconButton } from './IconButton';

@Component
export struct LocalSpeechModelCard {
  onReady: () => void = () => {};
  onDismiss?: () => void;
  @State private phase: string = 'checking';
  @State private received: number = 0;
  @State private error: string = '';
  private unsubscribe: (() => void) | undefined = undefined;
  private alive: boolean = false;

  aboutToAppear(): void {
    this.alive = true;
    this.unsubscribe = localSpeechModelStore.observe((state: LocalSpeechDownloadState) => {
      if (state.phase !== 'idle') {
        this.phase = state.phase; this.received = state.received; this.error = state.error;
        if (state.phase === 'ready') this.onReady();
      }
    });
    this.check();
  }
  aboutToDisappear(): void { this.alive = false; this.unsubscribe?.(); }

  private async check(): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (context === undefined) { this.phase = 'error'; this.error = '无法读取本地模型，请重新打开设置'; return; }
    const ready: boolean = await localSpeechModelStore.ready(getAIStorageContext(context));
    if (this.alive && !this.downloading()) this.phase = ready ? 'ready' : 'idle';
  }
  private downloading(): boolean { return this.phase === 'downloading' || this.phase === 'verifying'; }
  private async download(): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (context !== undefined) await localSpeechModelStore.download(getAIStorageContext(context));
  }
  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Text('Paraformer 本地识别').fontSize(17).fontWeight(FontWeight.Bold).fontColor(StudyColors.ink)
          .layoutWeight(1)
        if (this.onDismiss !== undefined) {
          IconButton({
            icon: $r('app.media.icon_close'),
            iconSize: 18,
            label: '关闭语音模型下载提示',
            onAction: () => this.onDismiss?.()
          }).id('speech-model-dismiss')
        }
      }.width('100%')
      Text('Paraformer-zh-streaming · INT8 · 约 237 MB。首次使用需下载模型，完成后可离线识别，录音在本机处理。')
        .fontSize(12).lineHeight(19).fontColor('#56675E')
      if (this.phase === 'ready') {
        Text('模型已下载，可以使用本地识别').id('speech-model-ready').fontSize(13).fontColor(StudyColors.forest)
      } else if (this.downloading()) {
        Progress({ value: Math.floor(this.received * 100 / LOCAL_SPEECH_BYTES), total: 100, type: ProgressType.Linear })
          .width('100%').color(StudyColors.forest)
        Text(this.phase === 'verifying' ? '正在校验模型文件…' :
          '已下载 ' + (this.received / 1000000).toFixed(1) + ' / 237.2 MB')
          .id('speech-model-progress').fontSize(12).fontColor(StudyColors.forest)
        Button('取消下载', { type: ButtonType.Normal }).id('speech-model-cancel')
          .height(40).fontSize(13).fontColor(StudyColors.forest).backgroundColor('#E9EDE2').borderRadius(12)
          .onClick(() => localSpeechModelStore.cancel())
      } else {
        if (this.error.length > 0) Text(this.error).id('speech-model-error').fontSize(12).fontColor('#864530')
        Button(this.phase === 'checking' ? '正在检查模型…' : this.received > 0 ? '继续下载本地语音模型' : '下载本地语音模型', { type: ButtonType.Normal })
          .id('speech-model-download').height(42).fontSize(14).fontColor(Color.White)
          .backgroundColor(StudyColors.forest).borderRadius(12).enabled(this.phase !== 'checking')
          .onClick(() => this.download())
        Text('通过 HF-Mirror 镜像或发布者的 Hugging Face 仓库下载，失败或持续低速时自动切换。支持断点续传，文件校验通过后才可使用。')
          .fontSize(11).lineHeight(17).fontColor('#657166')
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
