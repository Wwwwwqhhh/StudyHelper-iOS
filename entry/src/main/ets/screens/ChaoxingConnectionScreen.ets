
import webview from '@ohos.web.webview';
import { StudyColors } from '../theme/StudyTheme';
import { StudyRepository } from '../services/StudyRepository';
import { ChaoxingHomeworkService, CallbackHomeworkSitePort, HomeworkSitePage, HomeworkSiteItem, HomeworkRunResult,
  HOMEWORK_PAGE_SCRIPT, homeworkSiteUrl, HomeworkSiteError } from '../services/ChaoxingHomeworkService';
import { AgentModelBridge } from '../agent/AgentModelBridge';
import { aiConfigService } from '../services/AIConfigService';
import { aiCredentialStore } from '../services/AICredentialStore';
import { OpenAIChatService } from '../services/OpenAIChatService';
import { NativeAIHttpTransport } from '../services/AIHttpTransport';
import { isAIToolAllowed } from '../services/AIConfigParser';
import { normalizeCourseUrl } from '../services/CourseImportService';
import { MOBILE_WEB_USER_AGENT } from '../services/MobileWebUserAgent';

const CHAOXING_HOME: string = 'https://i.mooc.chaoxing.com';
const CHAOXING_LOGIN: string = 'https://passport2.chaoxing.com/';
const CHAOXING_LOGOUT: string = 'https://passport2.chaoxing.com/logout';

// Credentials stay in the site Web session. No password bridge is exposed.
@Component
export struct ChaoxingConnectionScreen {
  onClose: () => void = () => {};
  repository: StudyRepository | undefined = undefined;
  syncRequested: boolean = false;
  inlineMode: boolean = false;
  requestId: string = '';
  userText: string = '同步本学期学习通作业';
  onResult: (requestId: string,text: string,needsLogin: boolean) => void = () => {};
  onConnectionChange: (connected: boolean) => void = () => {};
  @State private running: boolean = false;
  @State private finished: boolean = false;
  @State private savedCourses: number = 0;
  @State private revealSite: boolean = false;
  @State private disconnecting: boolean = false;
  @State private candidates: HomeworkSiteItem[] = [];
  @State private bindingTitle: string = '';
  private chooser: ((item: HomeworkSiteItem | undefined) => void) | undefined = undefined;
  private service: ChaoxingHomeworkService | undefined = undefined;
  private alive: boolean = true;
  private started: boolean = false;
  private initialLoadTimer: number = -1;
  @State private initialLoadFailed: boolean = false;
  private waitingLogin: boolean = false;
  private requests: number = 0;
  private beganAt: number = 0;
  @State private loading: boolean = true;
  @State private siteAddress: string = CHAOXING_LOGIN;
  @State private message: string = '请在学习通页面完成登录，账号密码仅用于本站。';
  private controller: webview.WebviewController = new webview.WebviewController();
  private addressController: TextInputController = new TextInputController();

  private openAddress(): void {
    this.addressController.stopEditing();
    try {
      const url: string = normalizeCourseUrl(this.siteAddress);
      this.siteAddress = url;
      this.controller.loadUrl(url);
    } catch {
      this.message = '请输入有效的 HTTP 或 HTTPS 网页地址。';
    }
  }

  private disconnect(): void {
    if (this.disconnecting) return;
    this.addressController.stopEditing();
    this.disconnecting = true;
    try {
      this.controller.loadUrl(CHAOXING_LOGOUT);
    } catch {
      this.disconnecting = false;
      this.message = '未能打开学习通退出页面，请重试。';
    }
  }

  aboutToDisappear(): void {
    this.alive = false;
    this.stopInitialLoadWait();
    this.service?.cancel();
    this.chooser?.(undefined);
  }

  private stopInitialLoadWait(): void {
    if (this.initialLoadTimer !== -1) clearTimeout(this.initialLoadTimer);
    this.initialLoadTimer = -1;
  }

  private waitForInitialLoad(): void {
    this.stopInitialLoadWait();
    if (!this.syncRequested || this.started || !this.alive) return;
    this.initialLoadFailed = false;
    this.loading = true;

    this.initialLoadTimer = setTimeout(() => {
      this.initialLoadTimer = -1;
      this.failInitialLoad('学习通页面加载超时，请检查网络后重试加载。');
    }, 30000);
  }

  private failInitialLoad(message: string): void {
    if (!this.alive || !this.syncRequested || this.started) return;
    this.stopInitialLoadWait();
    this.loading = false;
    this.initialLoadFailed = true;
    this.message = message;
  }

  private retryInitialLoad(): void {
    if (!this.alive || this.running || this.started) return;
    this.waitForInitialLoad();
    try { this.controller.loadUrl(CHAOXING_HOME); }
    catch { this.failInitialLoad('未能打开学习通，请重试加载。'); }
  }

  private startSyncAfterLoad(url: string): void {
    if (!this.alive || !this.syncRequested || this.started || this.initialLoadFailed || url === 'about:blank') return;
    if (!this.allowed(url)) {
      this.failInitialLoad('学习通跳转到了不支持的地址，请重新加载或在设置中完成登录。');
      return;
    }
    this.stopInitialLoadWait();
    this.started = true;
    this.sync();
  }

  /** @throws {Error} Webview failures propagate through the site port to the sync result handler. */
  private async read(url: string, kind: string): Promise<HomeworkSitePage> {
    if (!isAIToolAllowed(aiConfigService.getActiveProfile(), 'open_homework_sync')) throw new Error('同步作业权限已关闭');
    if (!homeworkSiteUrl(url) || ++this.requests > 256 || Date.now()-this.beganAt > 600000) throw new Error('读取达到上限，请缩小范围后重试。');
    const route: string = url.split('?')[0];
    const paths: string[] = kind === 'detail' ? ['/work/task','/work/view','/work/dowork'] :
      kind === 'works' ? ['/work/list'] : kind === 'course' ? ['/visit/stucoursemiddle','/mycourse/stu'] :
        kind === 'courses' ? ['/visit/interaction'] : ['https://i.mooc.chaoxing.com'];
    if (!paths.some(path => route.endsWith(path) || (kind === 'space' && route === path+'/'))) throw new Error('未开放的采集入口');
    this.controller.loadUrl(url);
    for (let attempt: number = 0; attempt < 100; attempt++) {
      await new Promise<void>(resolve => setTimeout(resolve,300));
      if (!this.alive || this.service?.isCancelled()) throw new Error('同步已取消。');
      if (this.loading) continue;
      const raw: string = await this.controller.runJavaScript(HOMEWORK_PAGE_SCRIPT);
      let page: HomeworkSitePage = JSON.parse(raw) as HomeworkSitePage;
      if (typeof page === 'string') page = JSON.parse(page as string) as HomeworkSitePage;
      if (page.kind === 'login') { this.onConnectionChange(false); throw new HomeworkSiteError('login','登录已失效，请在页面完成登录后继续。'); }
      if (page.kind === 'courses' && page.account) this.onConnectionChange(true);
      if (page.kind === kind && (!['course','space'].includes(kind) || homeworkSiteUrl(page.next))) return page;
    }
    throw new HomeworkSiteError('timeout','页面未完整加载，请检查网络或登录状态。');
  }

  private async sync(): Promise<void> {
    if (this.running || this.repository === undefined) return;
    const config = aiConfigService.getResult();
    const profile = aiConfigService.getActiveProfile();
    if (config.status!=='configured' || config.config===undefined || !profile?.supportsToolCalling ||
      aiCredentialStore.getKey(profile.credentialId)===undefined) {
      this.message='请先在 AI 连接设置配置模型和密钥，并在 AI 工具权限开启同步作业，再启动作业 Agent。';
      this.onResult(this.requestId,this.message,false);return;
    }
    if (!isAIToolAllowed(profile, 'open_homework_sync')) {
      this.message='请在设置 → AI 工具权限中开启同步学习通作业';
      this.onResult(this.requestId,this.message,false);return;
    }
    this.running = true;
    const bindingId: string = this.requestId;
    this.finished = false;
    this.revealSite = false;
    this.requests = 0;
    this.beganAt = Date.now();
    const port: CallbackHomeworkSitePort = new CallbackHomeworkSitePort(
      (url: string,kind: string) => this.read(url,kind),
      (title: string,items: HomeworkSiteItem[]): Promise<HomeworkSiteItem | undefined> => {
        this.bindingTitle = title;
        this.candidates = items;
        const waitingSince: number = Date.now();
        return new Promise<HomeworkSiteItem | undefined>(resolve => {
          this.chooser = (item: HomeworkSiteItem | undefined) => {
            this.beganAt += Date.now()-waitingSince;
            resolve(item);
          };
        });
      },
      (text: string) => { this.message = text; });
    this.waitingLogin=false;
    this.service = new ChaoxingHomeworkService(this.repository,port,
      new AgentModelBridge(new OpenAIChatService(new NativeAIHttpTransport(),aiCredentialStore),config.config),
      (name: string): boolean => isAIToolAllowed(aiConfigService.getActiveProfile(), name));
    try {
      const result: HomeworkRunResult = await this.service.run(this.userText,bindingId);
      const succeeded: number = result.results.filter(item => item.status === 'ok').length;
      this.savedCourses = succeeded;
      this.message = (result.cancelled ? '同步已取消' : result.error ? 'Agent 尚未完成' : succeeded === result.results.length && result.results.length>0 ? '同步完成' : succeeded > 0 ? '部分课程未完成' : '同步未完成') +
        ' · ' + succeeded.toString() + '/' + result.results.length.toString() + ' 门课程\n' +
        result.results.map(item => item.course + '：' + item.message).join('\n') +
        (result.pendingCourses?.length ? '\n尚未处理：'+result.pendingCourses.join('、') : '') +
        (result.error ? '\n'+result.error : '') + (result.summary ? '\n\n学伴总结：'+result.summary : '');
      console.info('HomeworkAgent calls: '+JSON.stringify({modelCalls:result.modelCalls,toolCalls:result.toolCalls}));
      this.waitingLogin=!!result.error?.includes('登录');
      if (this.waitingLogin) this.revealSite=true;
      this.onResult(bindingId,this.message,this.waitingLogin);
      this.finished = true;
    } catch (error) {
      this.waitingLogin=error instanceof HomeworkSiteError && error.code==='login';
      this.message = this.waitingLogin ? '请在下方完成学习通登录，成功后 Agent 将继续本次请求。' :
        '同步未完成，请检查模型、登录状态或网络；已保存课程保留，可重试。';
      this.revealSite=this.waitingLogin;
      if (this.alive) this.onResult(bindingId,this.message,this.waitingLogin);
    } finally {
      this.running = false;
      this.candidates = [];
      this.chooser = undefined;
    }
  }

  private allowed(url: string): boolean {
    if (url === 'about:blank') return true;
    return /^https:\/\/([a-z0-9-]+\.)*chaoxing\.com(?::443)?(?:\/|$)/i.test(url);
  }

  @Builder
  connectionToolbar() {
    Row({ space: 2 }) {
      Button({ type: ButtonType.Normal }) {
        Image($r('app.media.icon_back')).width(18).height(18)
      }
      .id('chaoxing-browser-back')
      .accessibilityText('网页后退')
      .width(34).height(42)
      .backgroundColor(Color.Transparent)
      .enabled(!this.disconnecting)
      .onClick(() => { if (this.controller.accessBackward()) this.controller.backward(); })
      Button({ type: ButtonType.Normal }) {
        Image($r('app.media.icon_refresh')).width(18).height(18)
      }
      .id('chaoxing-browser-refresh')
      .accessibilityText('刷新网页')
      .width(34).height(42)
      .backgroundColor(Color.Transparent)
      .enabled(!this.disconnecting)
      .onClick(() => { this.controller.refresh(); })
      TextInput({ text: this.siteAddress, placeholder: '输入网页地址', controller: this.addressController })
        .id('chaoxing-url')
        .accessibilityText('网页地址')
        .type(InputType.URL)
        .enterKeyType(EnterKeyType.Go)
        .layoutWeight(1)
        .height(42).fontSize(12)
        .padding({ left: 6, right: 4 })
        .maxLength(4096)
        .backgroundColor(Color.Transparent)
        .enabled(!this.disconnecting)
        .onChange((value: string) => { this.siteAddress = value; })
        .onSubmit(() => this.openAddress())
      Button({ type: ButtonType.Normal }) {
        Image($r('app.media.icon_back')).width(17).height(17).rotate({ angle: 180 })
      }
      .id('chaoxing-go')
      .accessibilityText('前往')
      .width(34).height(42)
      .backgroundColor(Color.Transparent)
      .enabled(!this.disconnecting)
      .onClick(() => this.openAddress())
    }
    .padding({ left: 4, right: 4 })
    .margin({ left: 12, right: 12 })
    .backgroundColor(StudyColors.surface)
    .border({ width: 1, color: StudyColors.line })
    .borderRadius(23)
  }

  @Builder
  connectionHeader() {
    Row({ space: 10 }) {
      Text('连接学习通')
        .fontSize(21).fontWeight(FontWeight.Bold).fontColor(StudyColors.ink)
        .layoutWeight(1)
      Button('关闭')
        .id('chaoxing-close')
        .fontColor(StudyColors.forest).backgroundColor('#E9EDDF')
        .onClick(() => this.onClose())
    }
    .padding({ left: 16, right: 16, top: 12 })
    this.connectionToolbar()
    Text(this.disconnecting ? '正在退出学习通…' : this.loading ? '正在加载网页…' : this.message)
      .width('100%').padding({ left: 16, right: 16 })
      .fontSize(12).lineHeight(19).fontColor(StudyColors.muted)
  }

  build() {
    Column({ space: this.syncRequested ? 16 : 10 }) {
      if (!this.syncRequested) {
        this.connectionHeader()
      } else {
        Row() {
          Column({ space: 5 }) {
            Text('学习通作业同步').fontSize(this.inlineMode ? 14 : 24).fontWeight(FontWeight.Bold).fontColor(StudyColors.ink)
            if (!this.inlineMode) { Text('本机登录 · 仅用于读取课程作业').fontSize(11).fontColor(StudyColors.muted) }
          }.alignItems(HorizontalAlign.Start).layoutWeight(1)
          Button(this.running || this.inlineMode ? '取消同步' : '完成').id('chaoxing-sync-close').fontColor(StudyColors.forest)
            .backgroundColor('#E9EDDF').onClick(() => { this.service?.cancel(); this.chooser?.(undefined); this.onClose(); })
        }.width('100%')
        Text(this.loading && !this.running ? '正在加载学习通…' : this.message)
          .fontSize(12).lineHeight(19).fontColor(StudyColors.forest)
          .maxLines(this.inlineMode ? 5 : 30)
          .padding(14).width('100%').backgroundColor('#E8EDDA').borderRadius(14)
      }
      if (this.candidates.length > 0) {
        Text('为“' + this.bindingTitle + '”确认对应课程').fontSize(16).fontWeight(FontWeight.Medium).fontColor(StudyColors.ink)
        Text('请核对本学期课程；确认后自动复用，无法对应可跳过。').fontSize(11).fontColor(StudyColors.muted)
        Scroll() {
          Column({ space: 6 }) {
            ForEach(this.candidates,(item: HomeworkSiteItem) => {
              Button({ type: ButtonType.Normal }) {
                Column({space:4}) {
                  Text(item.title).fontSize(14).fontWeight(FontWeight.Medium)
                  if (item.description) { Text(item.description).fontSize(10).maxLines(2).fontColor(StudyColors.muted) }
                }.padding(8)
              }.width('100%').height(item.description ? 68 : 40)
                .fontColor(StudyColors.forest).backgroundColor('#E9EDDF').borderRadius(12)
                .onClick(() => { this.candidates = []; this.chooser?.(item); this.chooser = undefined; })
            },(item: HomeworkSiteItem) => item.key)
          }
        }.height(Math.min(this.candidates.length * 74,220)).width('100%')
        Button('跳过这门课').fontSize(12).fontColor(StudyColors.muted).backgroundColor('#EBEEE1')
          .onClick(() => { this.candidates = []; this.chooser?.(undefined); this.chooser = undefined; })
      }
      if (this.syncRequested && !this.running && !this.inlineMode) {
        Button('重试同步').fontColor(Color.White).backgroundColor(StudyColors.forest).onClick(() => this.sync())
        if (this.finished) {
          Button(this.revealSite ? '返回同步结果' : '查看学习通页面').fontSize(12).fontColor(StudyColors.forest)
            .backgroundColor('#EBEEE1').onClick(() => { this.revealSite = !this.revealSite; })
        }
      }
      if (this.syncRequested && this.initialLoadFailed && !this.running) {
        Button('重试加载学习通').id('chaoxing-retry-load')
          .fontColor(Color.White).backgroundColor(StudyColors.forest)
          .onClick(() => this.retryInitialLoad())
      }
      Stack() {

        Web({ src: this.syncRequested ? CHAOXING_HOME : CHAOXING_LOGIN, controller: this.controller })
        .onControllerAttached(() => {
          this.controller.setCustomUserAgent(MOBILE_WEB_USER_AGENT);
          this.waitForInitialLoad();
        })
        .javaScriptAccess(true).domStorageAccess(true)
        .onPageBegin(() => { if (!this.initialLoadFailed) this.loading = true; })
        .onPageEnd((event) => {
          if (event === undefined || event.url === 'about:blank') return;
          this.loading = false;
          if (!this.syncRequested) this.siteAddress = event.url;
          if (!this.allowed(event.url)) {
            if (this.syncRequested && !this.started) this.failInitialLoad('学习通跳转到了不支持的地址，请重新加载或在设置中完成登录。');
            else this.message = '';
            return;
          }
          this.startSyncAfterLoad(event.url);
          if (this.syncRequested && this.initialLoadFailed) return;
          if (this.running) return;
          this.controller.runJavaScript('(function(){if(document.getElementById("zne_kc_icon"))return 1;' +
            'return document.querySelector(\'input[type="password"]\') ? 2 : 0;})()')
            .then((value: string) => {
              const connected: boolean = value === '1';
              const loginPage: boolean = value === '2' || /^https:\/\/passport2\.chaoxing\.com\/login(?:[/?#]|$)/i.test(event.url);
              if (connected || loginPage) this.onConnectionChange(connected);
              if (connected && this.waitingLogin && this.syncRequested) { this.waitingLogin=false;this.sync();return; }
              if (this.disconnecting) {
                this.disconnecting = false;
                this.message = loginPage && !connected ? '已退出学习通，已导入作业保留。' : '未能确认学习通已退出，请重试。';
                return;
              }
              this.message = connected ? '已进入学习空间，登录信息保留在本机站点会话中。' :
                '请完成登录或验证；登录状态由学习通决定。';
            }).catch(() => {
              this.disconnecting = false;
              this.message = '请在页面中确认登录结果。';
            });
        })
        .onLoadIntercept(event => {
          if (event === undefined) return false;
          const address: string = event.data.getRequestUrl();
          if (/^http:\/\/([a-z0-9-]+\.)*chaoxing\.com(?:\/|$)/i.test(address)) {
            this.controller.loadUrl(address.replace(/^http:/i,'https:'));
            return true;
          }
          if (!this.syncRequested && !this.disconnecting) {
            if (address === 'about:blank') return false;
            try { normalizeCourseUrl(address); return false; } catch { return true; }
          }
          return !this.allowed(address);
        })
        .onErrorReceive(event => {
          if (event !== undefined && event.request.isMainFrame()) {
            if (this.syncRequested && !this.started) {
              this.failInitialLoad('学习通页面加载失败，请检查网络后重试加载。');
              return;
            }
            this.loading = false;
            this.disconnecting = false;
            this.message = this.syncRequested ? '页面加载失败，请检查网络后重新进入。' : '页面加载失败，请检查网络后刷新。';
            if (this.inlineMode && !this.running && this.alive) this.onResult(this.requestId,this.message,false);
          }
        })
        .width('100%').height('100%')
        if (!this.inlineMode && (this.running || (this.finished && !this.revealSite))) {
          Column({space:16}) {
            Text(this.finished ? this.savedCourses > 0 ? '本学期的清单，已更新。' : '本地清单保持原样。' : '正在整理课程作业…')
              .fontSize(20).fontWeight(FontWeight.Medium).fontColor(StudyColors.forest)
            Text(this.finished ? '成功课程已保存，未完成课程保留原记录。' : '只读取课表对应课程，不作答或提交。')
              .fontSize(12).fontColor(StudyColors.muted)
          }.width('100%').height('100%').justifyContent(FlexAlign.Center)
            .backgroundColor(StudyColors.paper).hitTestBehavior(HitTestMode.Block)
        }
      }.width('100%').height(this.inlineMode ? (this.revealSite ? 320 : 1) : '100%')
        .layoutWeight(this.inlineMode ? 0 : 1).opacity(this.inlineMode && !this.revealSite ? 0 : 1)
      if (!this.syncRequested) {
        Row() {
          Button('退出学习通连接')
            .id('chaoxing-disconnect')
            .height(44).layoutWeight(1)
            .fontColor('#FFFDF8').backgroundColor(StudyColors.forest)
            .enabled(!this.loading && !this.disconnecting)
            .onClick(() => this.disconnect())
        }
        .width('100%')
        .padding({ left: 12, right: 12, bottom: 12 })
      }
    }.padding(this.inlineMode ? 12 : this.syncRequested ? 20 : 0).width('100%').height(this.inlineMode ? undefined : '100%')
      .backgroundColor(StudyColors.paper).borderRadius(this.inlineMode ? 16 : 0)
  }
}
