import { StudyColors } from '../theme/StudyTheme';
import { getAIStorageContext } from '../services/AIStartupService';
import { LOCAL_NARRATION_WEIGHT_BYTES, localNarrationModelStore } from '../services/LocalNarrationModel';
import { LocalSpeechDownloadState } from '../services/LocalSpeechModelStore';
import { LocalNarrationOutput } from '../services/LocalNarrationOutput';
import { VOICE_CHAT_RATE } from '../services/TextToSpeechService';
import { registerSpeechCancellation } from '../services/SpeechLifecycle';

@Component
export struct LocalNarrationModelCard {
  @State private phase: string = 'checking';
  @State private received: number = 0;
  @State private error: string = '';
  @State private notice: string = '';
  @State private previewing: boolean = false;
  private alive: boolean = false;
  private unsubscribe: (() => void) | undefined;
  private unregister: (() => void) | undefined;
  private preview: LocalNarrationOutput | undefined;

  aboutToAppear(): void {
    this.alive = true;
    this.unsubscribe = localNarrationModelStore.observe((state: LocalSpeechDownloadState) => {
      if (state.phase === 'idle') return;
      this.phase = state.phase;
      this.received = state.received;
      this.error = state.error;
    });
    this.check();
  }

  aboutToDisappear(): void {
    this.alive = false;
    this.unsubscribe?.();
    this.stopPreview();
  }

  private async check(): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context) {
      this.phase = 'error';
      this.error = '无法读取本地朗读模型，请重新打开设置';
      return;
    }
    const ready: boolean = await localNarrationModelStore.ready(getAIStorageContext(context));
    if (this.alive && !this.downloading()) this.phase = ready ? 'ready' : 'idle';
  }

  private downloading(): boolean { return this.phase === 'downloading' || this.phase === 'verifying'; }

  private async download(): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (context) await localNarrationModelStore.download(getAIStorageContext(context));
  }

  private stopPreview(): void {
    const preview = this.preview;
    this.preview = undefined;
    this.unregister?.();
    this.unregister = undefined;
    this.previewing = false;
    if (preview) preview.dispose().catch(() => {});
  }

  private async playPreview(): Promise<void> {
    if (this.previewing) { this.stopPreview(); this.notice = '试听已停止'; return; }
    const context = this.getUIContext().getHostContext();
    if (!context) return;
    const preview = new LocalNarrationOutput(getAIStorageContext(context));
    this.preview = preview;
    this.previewing = true;
    this.unregister = registerSpeechCancellation(() => { this.stopPreview(); this.notice = '试听已停止'; });
    this.notice = '正在准备试听…';
    try {
      await preview.prepare();
      if (this.preview !== preview) return;
      const result: string = await preview.speak('你好，我是课间学伴。现在可以在本地朗读。', VOICE_CHAT_RATE);
      if (this.preview === preview) this.notice = result === 'completed' ? '试听播放完成' : '试听已停止';
    } catch (error) {
      if (this.preview === preview) this.notice = (error as Error).message || '试听失败，请重试';
    } finally {
      if (this.preview === preview) this.stopPreview();
    }
  }

  build() {
    Column({ space: 10 }) {
      Text('本地朗读').fontSize(17).fontWeight(FontWeight.Bold).fontColor(StudyColors.ink)
      Text('MeloTTS · 中文和英文。首次使用需下载模型，下载并校验后可离线朗读。')
        .fontSize(12).lineHeight(19).fontColor('#56675E')
      if (this.phase === 'ready') {
        Text('模型已下载，可以使用本地朗读').id('local-narration-ready').fontSize(13).fontColor(StudyColors.forest)
        Button(this.previewing ? '停止试听' : '试听', { type: ButtonType.Normal }).id('local-narration-preview')
          .height(42).fontSize(14).fontColor(Color.White).backgroundColor(StudyColors.forest).borderRadius(12)
          .onClick(() => this.playPreview())
        if (this.notice.length > 0) Text(this.notice).fontSize(12).fontColor(StudyColors.forest)
      } else if (this.downloading()) {
        Progress({ value: Math.min(99, Math.floor(this.received * 100 / LOCAL_NARRATION_WEIGHT_BYTES)),
          total: 100, type: ProgressType.Linear }).width('100%').color(StudyColors.forest)
        Text(this.phase === 'verifying' ? '正在校验模型文件…' :
          '已下载 ' + (this.received / 1000000).toFixed(1) + ' MB')
          .id('local-narration-progress').fontSize(12).fontColor(StudyColors.forest)
        Button('取消下载', { type: ButtonType.Normal }).id('local-narration-cancel')
          .height(40).fontSize(13).fontColor(StudyColors.forest).backgroundColor('#E9EDE2').borderRadius(12)
          .onClick(() => localNarrationModelStore.cancel())
      } else {
        if (this.error.length > 0) Text(this.error).fontSize(12).fontColor('#864530')
        Button(this.phase === 'checking' ? '正在检查模型…' :
          this.received > 0 ? '继续下载本地朗读模型' : '下载本地朗读模型', { type: ButtonType.Normal })
          .id('local-narration-download').height(42).fontSize(14).fontColor(Color.White)
          .backgroundColor(StudyColors.forest).borderRadius(12).enabled(this.phase !== 'checking')
          .onClick(() => this.download())
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
