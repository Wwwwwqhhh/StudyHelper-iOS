import { webview } from '@kit.ArkWeb';
import { currentPlatform } from '../services/CurrentPlatform';
import { CourseImportDraft } from '../models/CourseImportModels';
import { normalizeCourseUrl, courseUrlOrigin, parseCourseImport, unwrapCourseScriptResult } from '../services/CourseImportService';
import { MOBILE_WEB_USER_AGENT } from '../services/MobileWebUserAgent';
import { CourseImportPreview } from '../components/CourseImportPreview';
import { ImportNotice } from '../components/ImportNotice';
import { StudyColors } from '../theme/StudyTheme';
import { isAIToolAllowed } from '../services/AIConfigParser';
import { loadAgentGraph } from '../agent/NativeAgentEnvironment';
import { decodeAIConfigUtf8 } from '../services/AITextEncoding';
import { CoursePageSnapshot, CoursePageRegion, CoursePageBlock, CourseAgentOutcome } from '../models/CourseAgentModels';
import { parseCoursePageSnapshot } from '../services/CourseCandidateValidator';
import { CourseAgentService } from '../services/CourseAgentService';
import { OpenAIChatService } from '../services/OpenAIChatService';
import { NativeAIHttpTransport } from '../services/AIHttpTransport';
import { aiConfigService } from '../services/AIConfigService';
import { aiCredentialStore } from '../services/AICredentialStore';
import { courseImportTasks, CourseTaskBinding } from '../services/CourseImportTaskService';

@Component
export struct CourseImportScreen {
  @Prop taskCommitId: string = '';
  @State choosingStartDate: boolean = false;
  @State recognitionFailed: boolean = false;
  @Prop replacing: boolean = false;
  @Prop saving: boolean = false;
  @Prop @Watch('showSaveError') saveError: string = '';
  @Prop @Watch('handleBack') backRequest: number = 0;
  @State system: string = '';
  @State address: string = '';
  @State browsing: boolean = false;
  @State reading: boolean = false;
  @State loading: boolean = false;
  @State @Watch('showError') error: string = '';
  @State noticeTitle: string = '';
  @State noticeMessage: string = '';
  @State previewing: boolean = false;
  @State scopeReview: boolean = false;
  @State scopeRegions: CoursePageRegion[] = [];
  @State fullTermConfirmed: boolean = false;
  @State showingSource: boolean = false;
  @State sourceTitle: string = '';
  @State validatingSave: boolean = false;
  @State progress: string = '';
  @State draft: CourseImportDraft = {
    system: '', origin: '', academicTerm: '', entries: [], errors: [], warnings: [], duplicateCount: 0
  };
  onClose: () => void = () => {};
  onIssue: (text: string) => void = (text: string) => {};
  onSave: (draft: CourseImportDraft, date: string) => void = (draft: CourseImportDraft, date: string) => {};
  private controller: webview.WebviewController = new webview.WebviewController();
  private addressController: TextInputController = new TextInputController();
  private generation: number = 0;
  private alive: boolean = true;
  private initialUrl: string = 'about:blank';
  private snapshot: CoursePageSnapshot | undefined = undefined;
  private capturedText: string = '';
  private capturedUrl: string = '';
  private activeRequestId: string = '';
  private taskBinding: CourseTaskBinding | undefined = undefined;
  private agent: CourseAgentService = new CourseAgentService(
    new OpenAIChatService(new NativeAIHttpTransport(), aiCredentialStore), loadAgentGraph,
    (): boolean => isAIToolAllowed(aiConfigService.getActiveProfile(), 'open_course_import'));

  private showNotice(title: string, message: string): void {
    if (message.length === 0) return;
    this.addressController.stopEditing();
    this.noticeTitle = title;
    this.noticeMessage = message;
  }

  private showError(): void {
    this.showNotice('导入提示', this.error);
  }

  private showSaveError(): void {
    this.showNotice('保存未完成', this.saveError);
  }

  private dismissNotice(): void {
    this.noticeMessage = '';
    this.error = '';
  }

  private chooseSystem(system: string): void {
    courseImportTasks.invalidate(this.taskCommitId);
    this.recognitionFailed = false;
    this.agent.cancel();
    this.generation += 1;
    this.system = system;
    this.reading = false;
    this.scopeReview = false;
    this.previewing = false;
    this.snapshot = undefined;
    this.capturedText = '';
    this.error = '';
  }

  /** @throws {Error} A Webview back-navigation failure is propagated without changing the current page flow. */
  private handleBack(): void {
    if (this.noticeMessage.length > 0) {
      this.dismissNotice();
      return;
    }
    if (this.choosingStartDate) {
      this.choosingStartDate = false;
      return;
    }
    if (this.saving) {
      return;
    }
    if (this.scopeReview || this.reading) {
      this.agent.cancel();
      this.generation += 1;
      this.scopeReview = false;
      this.reading = false;
    } else if (this.previewing) {
      this.previewing = false;
    } else if (this.browsing) {
      this.goBack();
    } else {
      this.onClose();
    }
  }

  aboutToDisappear(): void {
    this.alive = false;
    this.generation += 1;
    this.agent.cancel();
    this.capturedText = '';
    this.snapshot = undefined;
    courseImportTasks.cancel(this.taskCommitId);
  }

  private openAddress(): void {
    this.addressController.stopEditing();
    try {
      const url: string = normalizeCourseUrl(this.address);
      this.agent.cancel();
      this.generation += 1;
      this.reading = false;
      this.error = url.startsWith('http:') ? (currentPlatform() === 'ios' ?
        '此网址使用明文 HTTP，请勿在不可信网络输入密码。若 iOS 无法打开页面，请使用学校提供的 HTTPS 网址。' :
        '注意：此网址使用明文 HTTP，请勿在不可信网络输入密码。') : '';
      this.address = url;
      if (this.browsing) {
        this.controller.loadUrl(url);
      } else {
        this.initialUrl = url;
        this.browsing = true;
      }
    } catch (error) {
      this.error = (error as Error).message;
    }
  }

  private async readPage(): Promise<void> {

    if (this.reading || this.loading) {
      return;
    }
    if (this.system.length === 0) {
      this.error = '请选择教务模板；不确定时请选择“其他教务系统（AI 通用识别）”。';
      return;
    }
    this.recognitionFailed = false;
    courseImportTasks.invalidate(this.taskCommitId);
    this.taskBinding = undefined;
    const generation: number = ++this.generation;
    const requestId: string = 'read-' + Date.now().toString() + '-' + generation.toString();
    this.reading = true;
    this.error = '';
    try {
      const origin: string = courseUrlOrigin(this.controller.getUrl());
      this.capturedUrl = this.controller.getUrl();
      this.activeRequestId = requestId;
      let ruleSystem: string = this.system;
      if (this.system === 'ai_generic') {
        const observe: string = await this.loadScript('observe.js');
        await this.controller.runJavaScript(observe);
        if (!this.alive || generation !== this.generation) return;
        const detected: string = unwrapCourseScriptResult(await this.controller.runJavaScript('window.__studyHelperDetectCourseSystem()'));
        ruleSystem = ['zhengfang_new', 'qiangzhi'].includes(detected) ? detected : '';
      }
      if (ruleSystem.length > 0) {
        try {
          const draft: CourseImportDraft = await this.readRule(ruleSystem, requestId, generation, origin);
          if (!this.alive || generation !== this.generation) return;
          if (draft.errors.length === 0 && draft.entries.length > 0) {
            if (this.system === 'ai_generic') draft.warnings.push('本次已自动匹配现有教务规则，在本机读取，未上传 AI。');
            this.draft = draft;
            this.stageLocalDraft(draft);
            this.onIssue('');
            this.previewing = true;
            return;
          }
          if (this.system !== 'ai_generic') {
            this.draft = draft;
            this.stageLocalDraft(draft);
            this.onIssue(draft.errors.join('；'));
            this.previewing = true;
            return;
          }
        } catch (error) {
          if (this.system !== 'ai_generic') throw error as Error;
        }
      }
      if (!this.alive || generation !== this.generation) return;
      const text: string = unwrapCourseScriptResult(await this.controller.runJavaScript(
        'window.__studyHelperCaptureCoursePage(' + JSON.stringify(requestId) + ')'));
      if (!this.alive || generation !== this.generation || this.controller.getUrl() !== this.capturedUrl) return;
      this.snapshot = parseCoursePageSnapshot(text, requestId, origin);
      if (this.snapshot.issues.length > 0) throw new Error(this.snapshot.issues.join('；'));
      this.capturedText = text;
      this.sourceTitle = unwrapCourseScriptResult(await this.controller.runJavaScript('document.title')).slice(0, 120);
      if (!this.alive || generation !== this.generation) return;
      this.showingSource = false;
      this.scopeRegions = this.snapshot.regions;
      this.fullTermConfirmed = false;
      this.scopeReview = true;
    } catch (error) {
      if (this.alive && this.generation === generation) {
        this.error = (error as Error).message;
        this.onIssue(this.error);
      }
    } finally {
      if (this.alive && this.generation === generation) this.reading = false;
    }
  }

  /** @throws {Error} Resource failures propagate to readPage's import error handling. */
  private async loadScript(name: string): Promise<string> {
    const context = this.getUIContext().getHostContext();
    if (context === undefined) throw new Error('无法读取应用内置脚本');
    return decodeAIConfigUtf8(await context.resourceManager.getRawFileContent('course-import/' + name));
  }

  /** @throws {Error} Resource and Webview failures propagate to readPage's rule/fallback handling. */
  private async readRule(system: string, requestId: string, generation: number, origin: string): Promise<CourseImportDraft> {
      const context = this.getUIContext().getHostContext();
      if (context === undefined) {
        throw new Error('无法读取应用内置脚本');
      }
      const bytes: Uint8Array = await context.resourceManager.getRawFileContent('course-import/extract.js');
      if (!this.alive || this.generation !== generation) {
        throw new Error('读取已取消');
      }
      const script: string = decodeAIConfigUtf8(bytes);
      await this.controller.runJavaScript(script + '\nwindow.__studyHelperStartImport(' +
        JSON.stringify(requestId) + ',' + JSON.stringify(system) + ');');
      const deadline: number = Date.now() + 30000;
      while (Date.now() < deadline) {
        if (!this.alive || this.generation !== generation) {
          throw new Error('读取已取消');
        }
        if (courseUrlOrigin(this.controller.getUrl()) !== origin) {
          throw new Error('网页已跳转，请在课表页重新读取');
        }
        const raw: string = await this.controller.runJavaScript('(function(){var s=window.__studyHelperCourseImport;' +
          'return s && s.requestId===' + JSON.stringify(requestId) + ' ? s.result : "";})()');
        const text: string = unwrapCourseScriptResult(raw);
        if (text.length > 0 && text !== 'null' && text !== 'undefined') {
          return parseCourseImport(text, requestId, system, origin, true);
        }
        await new Promise<void>((resolve: () => void) => { setTimeout(resolve, 250); });
      }
      throw new Error('读取超时，请确认登录状态并进入个人课表后重试');
  }

  private async recognizeSnapshot(): Promise<void> {
    const config = aiConfigService.getResult();
    if (config.config === undefined || aiConfigService.getActiveProfile() === undefined) {
      this.error = '请先在右上角设置中的“AI 连接设置”配置支持工具的模型；当前页面未上传。'; return;
    }
    const generation: number = this.generation;
    this.reading = true;
    this.recognitionFailed = false;
    this.error = '';
    try {
      const current: string = unwrapCourseScriptResult(await this.controller.runJavaScript(
        'window.__studyHelperCaptureCoursePage(' + JSON.stringify(this.activeRequestId) + ')'));
      if (!this.alive || generation !== this.generation || this.controller.getUrl() !== this.capturedUrl || current !== this.capturedText) {
        throw new Error('页面已发生变化，请返回网页重新读取。');
      }
      if (this.snapshot === undefined || !this.fullTermConfirmed) throw new Error('请确认当前为完整学期课表。');
      const snapshot: CoursePageSnapshot = JSON.parse(JSON.stringify(this.snapshot)) as CoursePageSnapshot;

      if (snapshot.coverage === 'unknown' && snapshot.issues.length === 0) snapshot.coverage = 'complete';
      const binding: CourseTaskBinding = courseImportTasks.bind(this.taskCommitId, snapshot.requestId,
        aiConfigService.getVersion().toString() + ':' + JSON.stringify(config.config));
      this.taskBinding = binding;
      courseImportTasks.recognize(binding);
      const result: CourseAgentOutcome = await this.agent.recognize(config.config, snapshot,
        (text: string): void => { if (this.alive && generation === this.generation) this.progress = text; },
        { readTimeoutMs: 120000, totalTimeoutMs: 300000 }, binding);
      if (!this.alive || generation !== this.generation) return;
      if (result.status === 'success' && result.draft !== undefined) {
        const verified: string = unwrapCourseScriptResult(await this.controller.runJavaScript(
          'window.__studyHelperCaptureCoursePage(' + JSON.stringify(this.activeRequestId) + ')'));
        if (!this.alive || generation !== this.generation || verified !== this.capturedText || this.controller.getUrl() !== this.capturedUrl) {
          throw new Error('识别期间页面已变化，未保存，请重新读取当前课表。');
        }
        this.draft = result.draft;
        this.onIssue('');
        this.draft.evidenceText = snapshot.regions.map((region: CoursePageRegion): string =>
          region.blocks.map((block: CoursePageBlock): string => block.id + ' · ' + block.text).join('\n')).join('\n\n');
        this.taskBinding = courseImportTasks.preview(binding, this.draft);
        this.scopeReview = false;
        this.previewing = true;
      } else if (result.status !== 'cancelled') {
        courseImportTasks.fail(binding);
        this.recognitionFailed = true;
        this.error = result.text;
        this.onIssue(this.error);
      }
    } catch (error) {
      if (this.alive && generation === this.generation) {
        this.recognitionFailed = true;
        if (this.taskBinding !== undefined) courseImportTasks.fail(this.taskBinding);
        this.error = (error as Error).message;
        this.onIssue(this.error);
      }
    } finally {
      if (this.alive && generation === this.generation) { this.reading = false; this.progress = ''; }
    }
  }

  /** @throws {Error} Webview navigation failures propagate to the existing page event boundary. */
  private goBack(): void {
    courseImportTasks.invalidate(this.taskCommitId);
    this.agent.cancel();
    this.generation += 1;
    this.reading = false;
    if (this.browsing && this.controller.accessBackward()) {
      this.controller.backward();
    } else {
      this.browsing = false;
      this.loading = false;
    }
  }

  private stageLocalDraft(draft: CourseImportDraft): void {
    const binding: CourseTaskBinding = courseImportTasks.bind(this.taskCommitId, this.activeRequestId, '');
    this.taskBinding = courseImportTasks.preview(binding, draft);
  }

  private async confirmSave(draft: CourseImportDraft, date: string): Promise<void> {

    if (this.validatingSave || this.saving) return;
    this.validatingSave = true;
    const generation: number = this.generation;
    try {
      const binding: CourseTaskBinding | undefined = this.taskBinding;
      if (binding === undefined || this.controller.getUrl() !== this.capturedUrl) throw new Error('网页已变化，请重新读取。');
      if (binding.configVersion.length > 0) {
        const current: string = unwrapCourseScriptResult(await this.controller.runJavaScript(
          'window.__studyHelperCaptureCoursePage(' + JSON.stringify(this.activeRequestId) + ')'));
        if (!this.alive || generation !== this.generation || current !== this.capturedText) throw new Error('网页已变化，请重新读取。');
      }
      if (!this.alive || generation !== this.generation) return;
      courseImportTasks.confirm(binding, binding.configVersion.length > 0 ?
        aiConfigService.getVersion().toString() + ':' + JSON.stringify(aiConfigService.getResult().config) : '', draft, date);
      this.onSave(draft, date);
    } catch (error) { if (this.alive) this.showNotice('保存前核对', (error as Error).message); }
    finally { this.validatingSave = false; }
  }

  @Builder
  scopePanel() {
    Column({ space: 12 }) {
      Text('已自动定位课表')
        .fontSize(23)
        .fontWeight(FontWeight.Bold)
        .fontColor(StudyColors.ink)
        .width('100%')
      Text('已扫描当前整页，自动整理以下课表区域及必要说明。将发送给当前模型：' +
        (aiConfigService.getActiveProfile()?.displayName || '尚未配置') +
        '。无需点选区域；此步骤不会保存课表。')
        .fontSize(12)
        .lineHeight(21)
        .fontColor(StudyColors.muted)
      Scroll() {
        Column({ space: 12 }) {
          Text((this.sourceTitle || '当前教务网页') + '\n来源：' + (this.snapshot?.origin || '') +
            '\n范围：' + (this.snapshot?.coverage === 'complete' ? '网页标识为完整学期' : '需你确认完整学期范围') +
            '\n大致定位到 ' + this.scopeRegions.length.toString() + ' 处课程及说明区域，实际课程以核对预览为准。')
            .fontSize(13).lineHeight(22).fontColor(StudyColors.ink).width('100%')
          Text('课程资料示例（节选）：\n' + this.scopeRegions.reduce((items: string[], region: CoursePageRegion): string[] =>
            items.concat(region.blocks.filter((block: CoursePageBlock): boolean => block.kind === 'course')
              .map((block: CoursePageBlock): string => block.text.slice(0, 100))), []).slice(0, 3).join('\n'))
            .fontSize(12).lineHeight(21).fontColor(StudyColors.muted).width('100%')
          Text('发送用途：提取课程、星期、节次与周次，供本机校验和你最终核对。仅发送本次冻结的课程区域、必要表头和图例；登录凭证不会发送。' +
            (this.snapshot?.issues.length ? '\n需注意：' + this.snapshot.issues.join('；') : '\n请核对已登录、已展开全部课程，且不是单周或未读完的分页。'))
            .fontSize(12).lineHeight(21).fontColor(StudyColors.muted).width('100%')
          Button(this.showingSource ? '收起原始资料' : '展开本次发送的原始资料').fontSize(12)
            .backgroundColor('#E9EDDF').fontColor(StudyColors.forest)
            .onClick(() => { this.showingSource = !this.showingSource; })
          if (this.showingSource) {
            ForEach(this.scopeRegions, (region: CoursePageRegion) => {
            Column({ space: 8 }) {
              Text(region.label)
                .fontSize(13)
                .fontColor(StudyColors.forest)
              ForEach(region.blocks, (block: CoursePageBlock) => {
                Text(block.id + ' · ' + block.text)
                  .fontSize(11)
                  .lineHeight(19)
                  .fontColor(StudyColors.ink)
                  .width('100%')
              }, (block: CoursePageBlock) => block.id)
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding(12)
            .backgroundColor(StudyColors.surface)
            .borderRadius(12)
          }, (region: CoursePageRegion) => region.id)
          }
        }
      }
      .layoutWeight(1)
      .width('100%')
      Button(this.fullTermConfirmed ? '已确认：当前页面为完整学期课表' : '点击确认：当前页面为完整学期课表')
        .id('course-confirm-coverage')
        .fontSize(12)
        .fontColor(StudyColors.forest)
        .backgroundColor('#E9EDDF')
        .enabled(!this.reading)
        .onClick(() => { this.fullTermConfirmed = !this.fullTermConfirmed; })
      if (this.progress.length > 0) {
        Text(this.progress)
          .fontSize(12)
          .fontColor(StudyColors.forest)
          .width('100%')
      }
      if (this.recognitionFailed && !this.reading) {
        Text('本次未保存。重试会重新请求模型，可能产生费用；也可返回网页重新核对。')
          .fontSize(11).lineHeight(18).fontColor(StudyColors.muted).width('100%')
      }
      Row({ space: 8 }) {
        Button(this.reading ? '停止识别' : '返回网页')
          .id('course-scope-back')
          .fontSize(13)
          .backgroundColor('#E9EDDF')
          .fontColor(StudyColors.forest)
          .onClick(() => this.handleBack())
        Button(this.reading ? '正在识别…' : (this.recognitionFailed ? '重试本次 AI 识别' : '允许本次 AI 识别'))
          .id('course-agent-recognize')
          .fontSize(13)
          .layoutWeight(1)
          .backgroundColor(StudyColors.forest)
          .fontColor('#FFFDF8')
          .enabled(!this.reading && this.fullTermConfirmed && this.scopeRegions.length > 0)
          .onClick(() => { this.recognizeSnapshot(); })
      }
    }
    .padding(20)
    .width('100%')
    .height('100%')
    .backgroundColor(StudyColors.paper)
  }

  build() {
    Stack() {
      Column({ space: 10 }) {
        Row({ space: 10 }) {
          Text('带回你的课表')
            .fontSize(21)
            .fontWeight(FontWeight.Bold)
            .fontColor(StudyColors.ink)
            .layoutWeight(1)
          Button('关闭')
            .id('course-import-close')
            .fontColor(StudyColors.forest)
            .backgroundColor('#E9EDDF')
            .enabled(!this.saving)
            .onClick(() => { this.agent.cancel(); this.generation += 1; this.onClose(); })
        }
          .padding({ left: 16, right: 16, top: 12 })
        Column({ space: 6 }) {
          Row({ space: 10 }) {
            Button('新版正方')
              .id('course-system-zhengfang')
              .fontSize(12)
              .height(34)
              .backgroundColor(this.system === 'zhengfang_new' ? StudyColors.forest : '#E9EDDF')
              .fontColor(this.system === 'zhengfang_new' ? '#FFFDF8' : StudyColors.forest)
              .enabled(!this.reading)
              .onClick(() => this.chooseSystem('zhengfang_new'))
            Button('强智网页版')
              .id('course-system-qiangzhi')
              .fontSize(12)
              .height(34)
              .backgroundColor(this.system === 'qiangzhi' ? StudyColors.forest : '#E9EDDF')
              .fontColor(this.system === 'qiangzhi' ? '#FFFDF8' : StudyColors.forest)
              .enabled(!this.reading)
              .onClick(() => this.chooseSystem('qiangzhi'))
          }
            .width('100%')
            .padding({ left: 16, right: 16 })
          Button('其他教务系统（AI 通用识别）')
            .id('course-system-other')
            .margin({ left: 16 })
            .fontSize(12)
            .height(34)
            .fontColor(this.system === 'ai_generic' ? '#FFFDF8' : StudyColors.forest)
            .backgroundColor(this.system === 'ai_generic' ? StudyColors.forest : '#E9EDDF')
            .enabled(!this.reading)
            .onClick(() => this.chooseSystem('ai_generic'))
        }
        .alignItems(HorizontalAlign.Start)
        Row({ space: 2 }) {
          Button({ type: ButtonType.Normal }) {
            Image($r('app.media.icon_back')).width(18).height(18)
          }
            .id('course-browser-back')
            .accessibilityText('后退')
            .width(34).height(42)
            .backgroundColor(Color.Transparent)
            .opacity(this.browsing && !this.reading ? 1 : 0.35)
            .enabled(this.browsing && !this.reading)
            .onClick(() => this.goBack())
          Button({ type: ButtonType.Normal }) {
            Image($r('app.media.icon_refresh')).width(18).height(18)
          }
            .id('course-browser-refresh')
            .accessibilityText('刷新')
            .width(34).height(42)
            .backgroundColor(Color.Transparent)
            .opacity(this.browsing && !this.reading ? 1 : 0.35)
            .enabled(this.browsing && !this.reading)
            .onClick(() => { this.controller.refresh(); })
          TextInput({ text: this.address, placeholder: '输入学校教务网址', controller: this.addressController })
            .id('course-url')
            .type(InputType.URL)
            .accessibilityText('学校网址')
            .layoutWeight(1)
            .height(42)
            .fontSize(12)
            .padding({ left: 6, right: 4 })
            .maxLength(4096)
            .backgroundColor(Color.Transparent)
            .enabled(!this.reading)
            .enterKeyType(EnterKeyType.Go)
            .onSubmit(() => this.openAddress())
            .onChange((value: string) => { this.address = value; })
          Button({ type: ButtonType.Normal }) {
            Image($r('app.media.icon_back')).width(17).height(17).rotate({ angle: 180 })
          }
            .id('course-go')
            .accessibilityText('前往')
            .width(34).height(42)
            .backgroundColor(Color.Transparent)
            .enabled(!this.reading)
            .onClick(() => this.openAddress())
        }
          .padding({ left: 4, right: 4 })
          .margin({ left: 12, right: 12 })
          .backgroundColor(StudyColors.surface)
          .border({ width: 1, color: StudyColors.line })
          .borderRadius(23)
        if (this.browsing) {
          Web({ src: this.initialUrl, controller: this.controller })
            .onControllerAttached(() => {
              this.controller.setCustomUserAgent(MOBILE_WEB_USER_AGENT);
            })
            .javaScriptAccess(true)
            .domStorageAccess(true)
            .onPageBegin(() => {
              courseImportTasks.invalidate(this.taskCommitId);
              this.agent.cancel();
              this.scopeReview = false;
              this.previewing = false;
              this.loading = true;
              this.generation += 1;
              this.reading = false;
            })
            .onPageEnd((event) => {
              this.loading = false;
              if (event !== undefined) {
                this.address = event.url;
              }
              // This installed ArkUI-X SDK lacks cross-platform window-new APIs.
              // Keep normal link/window.open navigation in this Web session.
              this.controller.runJavaScript('(function(){if(window.__studyHelperNavigation)return;' +
                'window.__studyHelperNavigation=true;function go(u){try{var v=document.createElement("a");v.href=u;' +
                'if(/^https?:$/.test(v.protocol))location.assign(v.href);}catch(e){}}' +
                'window.open=function(u){if(u)go(u);return null;};' +
                'document.addEventListener("click",function(e){var n=e.target;' +
                'while(n&&n.tagName!=="A")n=n.parentElement;' +
                'if(n&&n.target==="_blank"&&n.href)n.target="_self";},true);})()')
                .catch(() => { this.error = '网页新窗口处理不可用，请直接在地址栏打开教务页。'; });
            })
            .onErrorReceive((event) => {
              if (event !== undefined && event.request.isMainFrame()) {
                this.loading = false;
                this.error = '网页加载失败，请检查网络、网址或校园网访问条件后重试。';
              }
            })
            .onLoadIntercept((event) => {
              if (event === undefined) {
                return false;
              }
              const url: string = event.data.getRequestUrl();
              if (url === 'about:blank') {
                return false;
              }
              try { normalizeCourseUrl(url); return false; } catch { return true; }
            })
            .width('100%')
            .layoutWeight(1)
        } else {
          Blank().layoutWeight(1)
        }
        Row() {
          Button(this.reading ? '正在读取…' : '读取课表')
            .id('course-read')
            .height(44)
            .layoutWeight(1)
            .fontColor('#FFFDF8')
            .backgroundColor(StudyColors.forest)
            .enabled(this.browsing && !this.loading && !this.reading)
            .onClick(() => { this.readPage(); })
        }
          .padding({ left: 12, right: 12, bottom: 12 })
          .width('100%')
      }
        .width('100%')
        .height('100%')
        .backgroundColor(StudyColors.paper)
      if (this.previewing) {
        CourseImportPreview({
          pickerOpen: this.$choosingStartDate,
          draft: this.draft, replacing: this.replacing, busy: this.saving || this.validatingSave,
          onNotice: (text: string) => this.showNotice('课表核对提示', text),
          onWeeksConfirmed: (draft: CourseImportDraft) => {
            if (this.taskBinding === undefined) throw new Error('候选已失效，请重新读取。');
            this.taskBinding = courseImportTasks.supplement(this.taskBinding, draft);
          },
          onBack: () => { this.previewing = false; courseImportTasks.invalidate(this.taskCommitId); },
          onSave: (draft: CourseImportDraft, date: string) => { this.confirmSave(draft, date); }
        })
      } else if (this.scopeReview) {
        this.scopePanel()
      }
      if (this.noticeMessage.length > 0) {
        ImportNotice({ title: this.noticeTitle, message: this.noticeMessage, onClose: () => this.dismissNotice() })
      }
    }
      .width('100%')
      .height('100%')
  }
}
