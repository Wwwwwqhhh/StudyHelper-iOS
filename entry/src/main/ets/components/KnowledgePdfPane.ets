import { webview } from '@kit.ArkWeb';
import { KnowledgeFormat, KnowledgePage } from '../models/KnowledgeModels';

interface PdfResult { pages: KnowledgePage[]; error: string; warning: string; imageBase64?: string; }

@Component
export struct KnowledgePdfPane {
  @Prop @Watch('loadPdf') base64: string = '';
  @Prop format: KnowledgeFormat = 'pdf';
  @Prop extract: boolean = true;
  @Prop page: number = 1;
  @Prop capture: boolean = false;
  @Prop captureId: number = 0;
  onParsed: (pages: KnowledgePage[], error: string, warning?: string) => void = () => {};
  onCaptured: (id: number, base64: string) => void = () => {};
  private controller: webview.WebviewController = new webview.WebviewController();
  private ready: boolean = false;
  private alive: boolean = true;
  private token: number = 0;
  private timer: number = -1;

  aboutToAppear(): void {
    this.alive = true;
    this.timer = setTimeout(() => { this.waitForReader(Date.now() + 30000); }, 100);
  }

  aboutToDisappear(): void {
    this.alive = false;
    this.token++;
    clearTimeout(this.timer);
  }

  private async waitForReader(deadline: number): Promise<void> {

    if (!this.alive || this.ready) return;
    const value: string = await this.controller.runJavaScript('typeof window.openKnowledgePdf').catch(() => '');

    if (!this.alive || this.ready) return;
    if (value === 'function' || value === '"function"') {
      this.ready = true;
      this.loadPdf();
    } else if (Date.now() >= deadline) {
      this.fail('本机 Web 引擎无法加载离线资料模块');
    } else {
      this.timer = setTimeout(() => { this.waitForReader(deadline); }, 200);
    }
  }

  private loadPdf(): void {
    if (!this.ready || !this.base64 || !this.alive) return;

    const token: number = ++this.token;
    clearTimeout(this.timer);
    const script: string = 'void window.openKnowledgePdf(' + JSON.stringify(this.base64) + ',' +
      this.page + ',' + token + ',' + JSON.stringify(this.format) + ',' + this.extract + ',' + this.capture + ')';
    this.controller.runJavaScript(script).then(() => {
      if (this.alive && token === this.token) this.readResult(token, Date.now() + (this.capture ? 12000 : 240000));
    }).catch(() => {
      if (this.alive && token === this.token) this.fail('本机资料解析器无法启动');
    });
  }

  private fail(error: string): void {

    if (this.capture) this.onCaptured(this.captureId, '');
    else this.onParsed([], error);
  }

  private async readResult(token: number, deadline: number): Promise<void> {
    if (!this.alive || token !== this.token) return;
    const value: string = await this.controller.runJavaScript(
      'window.knowledgePdfResultToken===' + token + ' ? window.knowledgePdfResult : ""').catch(() => '');
    if (!this.alive || token !== this.token) return;
    if (value && value !== '""' && value !== 'null' && value !== 'undefined') {
      try {
        const text: string = value.startsWith('"') ? JSON.parse(value) as string : value;
        const result: PdfResult = JSON.parse(text) as PdfResult;
        if (this.capture) this.onCaptured(this.captureId, result.error ? '' : (result.imageBase64 ?? ''));
        else this.onParsed(result.pages, result.error, result.warning);
      } catch (_) {
        this.fail('资料解析结果无效');
      }
    } else if (Date.now() >= deadline) {
      this.fail('资料处理超时，请拆分资料后重试');
    } else {
      this.timer = setTimeout(() => { this.readResult(token, deadline); }, 250);
    }
  }

  build() {
    Web({ src: $rawfile('knowledge-pdf/index.html'), controller: this.controller })
      .javaScriptAccess(true).domStorageAccess(false).fileAccess(true).onlineImageAccess(false).blockNetwork(true)
      .onLoadIntercept((event) => event === undefined ||
        !/^(?:file|resource):\/\/.*\/knowledge-pdf\/index\.html$/.test(event.data.getRequestUrl()))
      .onErrorReceive((event) => {
        if (event !== undefined && event.request.isMainFrame() && this.alive) {
          clearTimeout(this.timer);
          this.fail('无法加载本机资料组件');
        }
      })
      .width('100%').height('100%')
  }
}
