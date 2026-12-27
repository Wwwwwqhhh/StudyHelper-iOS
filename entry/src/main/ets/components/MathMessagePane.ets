
import { webview } from '@kit.ArkWeb';
import { chatMathRenderScript, chatMathHeight, chatMathViewportHeight } from '../services/ChatMathService';
import { StudyColors } from '../theme/StudyTheme';

@Component
export struct MathMessagePane {
  @Prop @Watch('renderMessage') text: string = '';
  @Prop initialHeight: number = 80;
  @State private ready: boolean = false;
  @State private failed: boolean = false;
  @State private contentHeight: number = 80;
  @State private longMessage: boolean = false;
  onMeasured: (height: number) => void = (height: number) => {};
  private controller: webview.WebviewController = new webview.WebviewController();
  private loaded: boolean = false;
  private alive: boolean = true;
  private revision: number = 0;
  private loadTimer: number = -1;

  aboutToAppear(): void {
    this.alive = true;
    this.contentHeight = chatMathViewportHeight(this.initialHeight, this.getUIContext().px2vp(2048));
    this.loadTimer = setTimeout(() => {
      if (this.alive && !this.ready) { this.failed = true; console.warn('Chat math: local renderer timed out'); }
    }, 8000);
  }

  aboutToDisappear(): void {
    this.alive = false;
    this.loaded = false;
    this.revision += 1;
    clearTimeout(this.loadTimer);
  }

  private renderMessage(): void {
    if (!this.loaded || !this.alive || this.failed) return;
    const revision: number = ++this.revision;
    this.controller.runJavaScript(chatMathRenderScript(this.text, revision)).catch(() => {
      if (this.alive && revision === this.revision) {
        this.failed = true;
        clearTimeout(this.loadTimer);
        console.warn('Chat math: render script unavailable');
      }
    });
  }

  build() {
    Column({ space: 0 }) {
      Stack({ alignContent: Alignment.TopStart }) {
        if (!this.failed) {
          // Keep the Android Web surface opaque: dynamic opacity can leave a
          // rendered document invisible when the parent Scroll clips it.
          Web({ src: $rawfile('chat-math/index.html'), controller: this.controller })
            .javaScriptAccess(true)
            .domStorageAccess(false)
            .fileAccess(false)
            .onlineImageAccess(false)
            .blockNetwork(true)
            .onPageEnd(() => { this.loaded = true; this.renderMessage(); })
            .onConsole((event) => {
              if (event === undefined || !this.alive || this.revision < 1) return true;
              const height: number = chatMathHeight(event.message.getMessage(), this.revision);
              if (height > 0) {
                this.contentHeight = chatMathViewportHeight(height, this.getUIContext().px2vp(2048));
                this.longMessage = height > this.contentHeight;
                this.ready = true;
                clearTimeout(this.loadTimer);
              }
              return true;
            })
            .onErrorReceive((event) => {
              if (event !== undefined && event.request.isMainFrame() && this.alive) this.failed = true;
            })
            .onLoadIntercept((event) => {
              if (event === undefined) return true;
              const url: string = event.data.getRequestUrl();
              return url !== 'about:blank' && !/^(?:file|resource):\/\/.*\/chat-math\/index\.html$/.test(url);
            })
            .width('100%')
            .height(this.contentHeight)
        }
        if (!this.ready || this.failed) {
          Scroll() {
            Text(this.text).fontSize(14).lineHeight(23).fontColor(StudyColors.ink).width('100%').padding(16)
          }.width('100%').height(this.contentHeight).backgroundColor(StudyColors.surface)
        }
      }.width('100%')
      if (this.failed) {
        Text('排版暂不可用，已保留原文').fontSize(11).fontColor(StudyColors.muted).padding(10).width('100%')
      } else if (this.longMessage && this.ready) {
        Text('此回答较长，可在消息内上下滑动；长公式可左右滑动。')
          .fontSize(11).lineHeight(18).fontColor(StudyColors.muted).padding(10).width('100%')
      }
    }
    .width('100%')
    .backgroundColor(StudyColors.surface)
    .onAreaChange((_oldArea: Area, area: Area) => {
      if (this.alive) this.onMeasured(Number(area.height));
    })
  }
}
