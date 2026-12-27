import { KeyboardAvoidMode } from '@kit.ArkUI';
import { generateWrongQuestionAnswer } from '../services/WrongQuestionAnalysisNative';
import { AIToolSettingsSheet } from '../components/AIToolSettingsSheet';
import { isAIToolAllowed } from '../services/AIConfigParser';
import { loadAgentGraph } from '../agent/NativeAgentEnvironment';
import { DemoCourse, DemoMessage, DemoTask } from '../models/StudyModels';
import { aiConfigService } from '../services/AIConfigService';
import { aiCredentialStore } from '../services/AICredentialStore';
import { initializeAIResources, getAIStorageContext } from '../services/AIStartupService';
import { StudyConversation, StudySession } from '../models/StudyPersistenceModels';
import { StudyRepository } from '../services/StudyRepository';
import { openStudyRepository } from '../services/NativeStudyDatabase';
import { ConversationHistorySheet } from '../components/ConversationHistorySheet';
import { DeletionConfirmation } from '../components/DeletionConfirmation';
import { TaskCompletionDialog } from '../components/TaskCompletionDialog';
import { OpenAIChatService } from '../services/OpenAIChatService';
import { NativeAIHttpTransport } from '../services/AIHttpTransport';
import { AIConversation } from '../services/AIConversation';
import { AIKeySheet } from '../components/AIKeySheet';
import { AIConnectionService } from '../services/AIConnectionService';
import { StudyColors } from '../theme/StudyTheme';
import { createDemoCourses, createDemoTasks } from '../mock/PrototypeData';
import { AppHeader } from '../components/AppHeader';
import { BottomNavigation, MAIN_TAB_ORDER } from '../components/BottomNavigation';
import { BottomSheet } from '../components/BottomSheet';
import { ScheduleScreen } from '../screens/ScheduleScreen';
import { TasksScreen } from '../screens/TasksScreen';
import { ChatScreen } from '../screens/ChatScreen';
import { SettingsScreen } from '../screens/SettingsScreen';
import { common } from '@kit.AbilityKit';
import { HomeworkReminderScreen } from '../screens/HomeworkReminderScreen';
import { HomeworkReminderSettings, HomeworkReminderRule, reminderHours } from '../services/HomeworkReminderPlan';
import { allowHomeworkNotifications, loadHomeworkReminderSettings, saveHomeworkReminderSettings,
  syncHomeworkReminders } from '../services/NativeHomeworkReminders';
import { KnowledgeLibraryScreen } from '../screens/KnowledgeLibraryScreen';
import { KnowledgeCitation } from '../services/KnowledgeCitations';
import { initializeKnowledgeLibrary } from '../services/NativeKnowledgeLibrary';
import { KnowledgePdfPane } from '../components/KnowledgePdfPane';
import { KnowledgeFormat } from '../models/KnowledgeModels';
import { readKnowledgeFile } from '../services/NativeKnowledgeFiles';
import { ChaoxingConnectionScreen } from '../screens/ChaoxingConnectionScreen';
import { isHomeworkSyncIntent } from '../services/ChaoxingHomeworkService';
import { CourseImportScreen } from '../screens/CourseImportScreen';
import { CourseImportDraft, CourseSchedule, CourseScheduleEntry, CourseTimetable } from '../models/CourseImportModels';
import { CourseTimeSheet } from '../components/CourseTimeSheet';
import { createDefaultCourseTimetable } from '../services/CourseTimetableService';
import { courseToday, courseScheduleFocus } from '../services/CourseScheduleDate';
import { PendingStudyReply } from '../models/StudyAppModels';
import { ChatAttachment } from '../services/ChatAttachment';
import { CourseActions } from '../application/CourseActions';
import { TaskActions } from '../application/TaskActions';
import { AISettingsActions } from '../application/AISettingsActions';
import { ChatActions } from '../application/ChatActions';
import { ConversationActions } from '../application/ConversationActions';
import { SpeechSettingsSheet } from '../components/SpeechSettingsSheet';
import { cancelActiveSpeech, prepareActiveSpeech, pauseVisibleVoiceChat, voiceAppIsForeground } from '../services/SpeechLifecycle';
import { speechConfigStore } from '../services/SpeechConfigStore';
import { currentPlatform } from '../services/CurrentPlatform';
import { WrongQuestionsScreen } from '../screens/WrongQuestionsScreen';
import { WrongQuestionStore } from '../services/WrongQuestionStore';
import { WrongQuestion } from '../models/WrongQuestionModels';
import { wrongQuestionFocusedPrompt } from '../services/WrongQuestionAnalysisService';
import { RootBackService } from '../services/RootBackService';
import { backgroundStudyHelper } from '../services/NativeWrongQuestionImages';
import { seedWrongQuestionExamples } from '../services/WrongQuestionExampleService';
import { bindScheduleWidgetNavigation, publishScheduleWidget } from '../services/NativeScheduleWidget';
import { makeScheduleWidgetSnapshot, emptyScheduleWidgetSnapshot } from '../services/ScheduleWidgetData';



interface KnowledgeCaptureRequest {
  id: number;
  format: KnowledgeFormat;
  page: number;
  base64: string;
}

@Entry
@Component
struct Index {
  @StorageProp('androidWindowHeightVp') private androidWindowHeightVp: number = 0;
  @StorageLink('scheduleWidgetRequested') @Watch('openWidgetSchedule') private scheduleWidgetRequested: boolean = false;
  @State private confirmWidgetExit: boolean = false;
  private iosWidgetPending: boolean = false;
  private iosWidgetTimer: number = -1;
  private widgetCancelledSync: string = '';
  @State private pageHeightVp: number = 0;
  @State private iosTopInset: number = 0;
  @State private iosKeyboardShown: boolean = false;
  private releaseIOSPage?: () => void;
  private iosPageGeneration: number = 0;
  private iosScheduleRevision: number = 0;
  private pageWindowX: number = 0;
  private pageWindowY: number = 0;
  private settingsRevealX: number = 0;
  private settingsRevealY: number = 0;
  @State private settingsRevealTarget: string = '';
  @State selectedTab: number = 3;
  @State private wrongQuestionSubpage: boolean = false;
  @State private knowledgeOpen: boolean = false;
  private knowledgeCitation: KnowledgeCitation | undefined = undefined;
  private knowledgeBack: (() => boolean) | undefined = undefined;
  private notebookStore: WrongQuestionStore|undefined = undefined;
  private wrongQuestionBack: (() => boolean)|undefined = undefined;
  private rootBack: RootBackService = new RootBackService();
  @State selectedDay: number = 0;
  @State taskFilter: number = 1;
  @State @Watch('refreshHomeworkReminders') tasks: DemoTask[] = [];
  @StorageProp('homeworkReminderResume') @Watch('refreshHomeworkReminders') homeworkReminderResume: number = 0;
  @State private reminderSettings: HomeworkReminderSettings = { enabled: false, rules: [] };
  @State private reminderBusy: boolean = false;
  @State private reminderReady: boolean = false;
  @State private reminderNotice: string = '';
  private reminderSyncRevision: number = 0;
  @State messages: DemoMessage[] = [];
  @State inputText: string = '';
  @State draftTitle: string = '';
  @State draftCourse: string = '';
  @State draftDeadline: string = '';
  @State draftPublished: string = '';
  @State draftStatus: string = 'pending';
  @State draftScore: string = '';
  @State completionTaskId: string = '';
  @State completionStage: string = '';
  @State completionScore: string = '';
  @State homeworkSyncRequested: boolean = false;
  @State chaoxingStatus: number = -1;
  @State private homeworkRequestId: string = '';
  private homeworkUserText: string = '';
  private homeworkSession: string = '';
  private homeworkUserId: number = 0;
  private homeworkReplySaved: boolean = false;
  private homeworkFinishQueue: Promise<void> = Promise.resolve();
  @State editingTaskId: string = '';
  @State sessions: StudySession[] = [];

  @State sessionId: string = '';

  private startupSessionId: string = '';
  @State sessionMode: string = 'demo';
  @State sessionModelName: string = '';
  @State hasOlder: boolean = false;
  @State chatReadOnly: boolean = false;
  @State storageReady: boolean = false;
  @State storageError: string = '';
  @State dataBusy: boolean = false;
  @State savingReply: boolean = false;
  @State notice: string = '';
  @State sheet: string = '';
  @State deletionKind: string = '';
  @State deletionId: string = '';
  @State activeCourse: DemoCourse = createDemoCourses()[0];
  @State thinking: boolean = false;
  @State tutoring: boolean = false;
  @State chatMode: string = 'regular';
  @State pendingTask: boolean = false;
  @State taskStage: number = 0;
  @State cloudConfigured: boolean = false;
  @State chatStatus: string = '正在读取模型配置…';
  @State keyDraft: string = '';
  @State urlDraft: string = '';
  @State modelFilter: string = '';
  @State modelChoices: string[] = [];
  @State fetchingModels: boolean = false;
  @State testingConnection: boolean = false;
  @State connectionTestMessage: string = '';
  @State connectionTestSucceeded: boolean = false;
  @State activeModelName: string = '';
  @State savingKey: boolean = false;
  @State keyError: string = '';
  @State courseTools: boolean = false;
  @State courseImporting: boolean = false;
  @State courseImportError: string = '';
  @State courseBackRequest: number = 0;
  @State courseEntries: CourseScheduleEntry[] = [];
  @State courseStartDate: string = '';
  @State courseTerm: string = '';
  @State courseTimetable: CourseTimetable = createDefaultCourseTimetable();
  @State courseTimeError: string = '';
  @State scheduleWeek: number = 1;
  @State todayDate: string = courseToday();
  @State private knowledgeCaptures: KnowledgeCaptureRequest[] = [];
  private knowledgeCaptureId: number = 0;
  private knowledgeCaptureTimer: number = -1;
  private resolveKnowledgeCapture: ((base64: string) => void) | undefined;

  initialized: boolean = false;
  repository: StudyRepository | undefined = undefined;
  turnGeneration: number = 0;
  pendingReply: PendingStudyReply | undefined = undefined;
  alive: boolean = true;
  aiConversation: AIConversation = new AIConversation(
    new OpenAIChatService(new NativeAIHttpTransport(), aiCredentialStore), (): StudyRepository | undefined => this.repository,
    loadAgentGraph, (name: string): boolean => isAIToolAllowed(aiConfigService.getActiveProfile(), name));
  aiConnection: AIConnectionService = new AIConnectionService(
    new NativeAIHttpTransport(), aiConfigService, aiCredentialStore);

  private courseClockTimer: number = -1;
  chatScroller: Scroller = new Scroller();
  private scheduleScroller: Scroller = new Scroller();
  private taskScroller: Scroller = new Scroller();
  private mainTabSwiper: SwiperController = new SwiperController();
  private mainTabWidth: number = 0;
  private bottomDragPosition: number = 0;
  inputController: TextAreaController = new TextAreaController();
  draftController: TextInputController = new TextInputController();
  messageId: number = 1;
  replyTimer: number = -1;
  private noticeTimer: number = -1;
  courseActionId: string = '';
  courseActionSession: string = '';
  currentImportId: string = '';
  expectedImportId: string = '';
  courseCommitId: string = '';
  courseLastIssue: string = '';
  private scrollTimer: number = -1;

  aboutToAppear(): void {
    this.alive = true;
    this.aiConversation.setKnowledgePageRenderer((format, path, page, allowed) =>
      this.captureKnowledgePage(format, path, page, allowed));
    if (currentPlatform() === 'ios') this.setupIOSPage();
    this.updateCourseClock();
    bindScheduleWidgetNavigation();
    this.openWidgetSchedule();

    const context = this.getUIContext().getHostContext();
    if (context === undefined) {
      this.chatStatus = '无法获取应用上下文，请重新启动应用';
      return;
    }
    initializeAIResources(context).then(async () => {
      initializeKnowledgeLibrary(getAIStorageContext(context)).catch((error: Error) => {
        console.warn('Knowledge library initialization failed: '+error.message);
      });
      if (!this.alive) {
        return;
      }
      this.initialized = true;
      this.updateChatStatus();
      console.info('AI config status: ' + aiConfigService.getResult().status);
      await this.initializeLocalData();
    });
  }

  aboutToDisappear(): void {
    if (currentPlatform() === 'ios') {
      this.iosPageGeneration++;
      this.iosScheduleRevision++;
      this.releaseIOSPage?.();
      this.releaseIOSPage = undefined;
      this.iosKeyboardShown = false;
    }
    pauseVisibleVoiceChat();
    cancelActiveSpeech();
    this.alive = false;
    this.finishKnowledgeCapture(this.knowledgeCaptureId, '');
    this.knowledgeCaptureId++;
    if (this.iosWidgetPending) this.cancelIOSWidget();
    this.turnGeneration += 1;
    this.aiConversation.reset();
    this.aiConnection.cancel();
    this.keyDraft = '';
    clearTimeout(this.replyTimer);
    clearTimeout(this.noticeTimer);
    clearTimeout(this.scrollTimer);
    clearTimeout(this.courseClockTimer);
  }

  private async captureKnowledgePage(format: KnowledgeFormat, path: string, page: number,
    allowed: () => boolean): Promise<string> {
    const context = this.getUIContext().getHostContext();
    if (context === undefined || !this.alive || !allowed()) return '';
    this.finishKnowledgeCapture(this.knowledgeCaptureId, '');
    const id: number = ++this.knowledgeCaptureId;
    const base64: string = await readKnowledgeFile(path, getAIStorageContext(context).filesDir);
    if (!base64 || !this.alive || !allowed() || id !== this.knowledgeCaptureId) return '';
    return new Promise<string>((resolve) => {
      this.resolveKnowledgeCapture = resolve;
      this.knowledgeCaptures = [{ id, format, page, base64 }];
      this.knowledgeCaptureTimer = setTimeout(() => this.finishKnowledgeCapture(id, ''), 16000);
    });
  }

  private finishKnowledgeCapture(id: number, base64: string): void {
    if (id !== this.knowledgeCaptureId || this.resolveKnowledgeCapture === undefined) return;
    const resolve = this.resolveKnowledgeCapture;
    this.resolveKnowledgeCapture = undefined;
    clearTimeout(this.knowledgeCaptureTimer);
    this.knowledgeCaptures = [];
    resolve(base64);
  }

  private async initializeLocalData(): Promise<void> {

    if (this.dataBusy || this.savingReply) {
      return;
    }
    this.dataBusy = true;
    try {
      const context = this.getUIContext().getHostContext();
      if (context === undefined) {
        throw new Error('No application context');
      }
      if (this.repository === undefined) {
        this.repository = await openStudyRepository(getAIStorageContext(context));
      }
      await this.repository.initialize(createDemoTasks());
      this.notebookStore = this.repository.wrongQuestions();
      this.notebookStore.setAnswerGenerator(generateWrongQuestionAnswer);
      try { await seedWrongQuestionExamples(getAIStorageContext(context),this.notebookStore); }
      catch { this.showNotice('示例错题初始化失败，已有记录保留；重新启动可重试。'); }
      const pendingCommit: string = await this.repository.readPendingCourseImportCommit();

      if (pendingCommit.length > 0) {
        const receipt: string = await this.repository.readCourseImportReceipt(pendingCommit);
        this.showNotice(receipt.length > 0 ? '上次课表已保存，可到课表页核对' : '上次导入未提交，旧课表保留');
        await this.repository.acknowledgeCourseImportCommit(pendingCommit);
      }
      const tasks: DemoTask[] = await this.repository.listTasks();
      const schedule: CourseSchedule | undefined = await this.repository.readSchedule();
      const timetable: CourseTimetable = await this.repository.readCourseTimetable();

      const restoreId: string = this.startupSessionId.length > 0 ? (this.sessionId || this.startupSessionId) : '';
      const conversation: StudyConversation = restoreId.length > 0 ? await this.repository.openSession(restoreId) :
        (await this.repository.readReusableStartupSession(this.cloudConfigured ? 'cloud' : 'demo', this.activeModelName)) ??
          await this.repository.createSession(this.cloudConfigured ? 'cloud' : 'demo', this.activeModelName, this.welcomeMessages());
      this.startupSessionId = conversation.session.id;
      if (!this.alive) {
        return;
      }
      this.tasks = tasks;
      this.courseTimetable = timetable;
      this.applySchedule(schedule);
      this.storageReady = true;
      this.storageError = '';
      this.initializeHomeworkReminders();
      this.applyConversation(conversation);
      await this.refreshSessions();
      console.info('Study storage ready');
    } catch (error) {
      console.error('Study storage initialization failed: ' + (error as Error).message);
      this.storageReady = false;
      this.storageError = '本地记录读取失败，未覆盖原有数据。请重试读取。';
    } finally {
      this.dataBusy = false;
      if (this.iosWidgetPending) this.resumeIOSWidget();
    }
  }

  applyConversation(conversation: StudyConversation): void {
    return ConversationActions.applyConversation(this, conversation);
  }

  refreshSessions(): Promise<void> {
    return ConversationActions.refreshSessions(this);
  }

  canWrite(): boolean {
    if (!this.storageReady || this.repository === undefined) {
      this.showNotice('本地存储尚未就绪，请先重试读取');
      return false;
    }
    if (this.dataBusy || this.savingReply) {
      this.showNotice('正在保存，请稍后再试');
      return false;
    }
    return true;
  }

  private async retryStorage(): Promise<void> {
    if (this.pendingReply !== undefined) {
      await this.saveReply(this.pendingReply);
    } else {
      await this.initializeLocalData();
    }
  }

  private setupIOSPage(): void {
    const generation = ++this.iosPageGeneration;
    this.releaseIOSPage?.();
    try {
      this.getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.RESIZE);
    } catch {
      console.warn('iOS keyboard resize unavailable');
    }
    import('../services/IOSPageEvents').then(ios => {
      if (!this.alive || generation !== this.iosPageGeneration) return;
      this.releaseIOSPage = ios.bindIOSPageEvents(() => { this.handlePageBack(true); },
        (shown: boolean) => { this.iosKeyboardShown = shown; }, () => { this.refreshIOSSchedule(); },
        (top: number) => { this.iosTopInset = top; });
    }).catch(() => { console.warn('iOS page adapter unavailable'); });
  }

  onBackPress(): boolean {
    return this.handlePageBack(false);
  }

  private handlePageBack(iosEdge: boolean): boolean {
    if (this.confirmWidgetExit) { this.cancelIOSWidget(); return true; }
    if (this.knowledgeOpen || this.sheet === 'knowledge-library') {
      if (this.knowledgeBack !== undefined) this.knowledgeBack();
      else this.closeKnowledgeLibrary();
      return true;
    }
    if (this.sheet === 'ai-tools' || this.sheet === 'homework-reminders') { this.sheet = 'settings'; return true; }
    if (this.sheet === 'speech-settings') {
      if (speechConfigStore.isSaving()) return true;
      this.sheet = 'settings';
      return true;
    }
    if (cancelActiveSpeech(iosEdge)) return true;
    if (this.completionStage!=='') { TaskActions.closeCompletion(this);return true; }
    if (this.courseImporting) {
      this.courseBackRequest += 1;
      return true;
    }
    if (this.deletionKind !== '') {
      this.deletionKind = '';
      this.deletionId = '';
      return true;
    }
    if (this.sheet === 'course-time') {
      if (!this.dataBusy) this.sheet = 'settings';
      return true;
    }
    if (this.sheet === 'chaoxing') {
      this.closeHomework();
      return true;
    }
    if (this.sheet === 'ai-key') {
      if (!this.savingKey) {
        this.closeKeySheet();
      }
      return true;
    }
    if (this.sheet === 'settings') {
      this.closeSettings();
      return true;
    }
    if (this.sheet !== '') {
      this.sheet = '';
      return true;
    }
    if (this.selectedTab === 4 && this.wrongQuestionBack?.()) { this.rootBack.reset();return true; }

    if (iosEdge) return false;
    if (currentPlatform() === 'ios') {
      this.showNotice('请使用系统手势或主屏幕按钮返回主屏幕');
      return true;
    }
    if (this.rootBack.press(Date.now()) === 'background') {
      pauseVisibleVoiceChat();
      const context=this.getUIContext().getHostContext();
      if(context!==undefined)backgroundStudyHelper(getAIStorageContext(context),currentPlatform())
        .catch(()=>{prepareActiveSpeech();this.showNotice('暂时无法退到后台，请使用系统主页键');});
      else prepareActiveSpeech();
    } else this.showNotice('再次点击以退出应用');
    return true;
  }

  private voiceChatPageVisible(): boolean {
    return this.selectedTab===3&&this.sheet===''&&!this.courseImporting&&!this.knowledgeOpen&&
      !this.wrongQuestionSubpage&&this.deletionKind===''&&this.completionStage===''&&!this.confirmWidgetExit;
  }

  switchTab(tab: number): void {
    this.rootBack.reset();
    if (tab !== this.selectedTab) { pauseVisibleVoiceChat(); cancelActiveSpeech(); }
    if (tab !== this.selectedTab && (tab === 1 || this.selectedTab === 1)) this.focusScheduleToday();
    if (this.selectedTab === 3) {
      this.inputController.stopEditing();
    }
    if (tab !== this.selectedTab) {
      if (this.selectedTab === 1) {
        this.scheduleScroller.scrollEdge(Edge.Top);
      }
      if (this.selectedTab === 2) this.taskScroller.scrollEdge(Edge.Top);

      if (this.selectedTab === 2 || tab === 2) this.taskFilter = 1;
    }
    this.selectedTab = tab;
    if (tab === 3) {

      this.scrollChat();
    }
  }

  private updateCourseClock(): void {
    clearTimeout(this.courseClockTimer);
    const date: string = courseToday();
    if (date !== this.todayDate && this.selectedTab === 1) this.focusScheduleToday();
    this.todayDate = date;
    this.courseClockTimer = setTimeout(() => {
      if (this.alive) {
        this.updateCourseClock();
      }
    }, 30000);
  }

  private async initializeHomeworkReminders(): Promise<void> {
    if (this.reminderReady) { this.refreshHomeworkReminders(); return; }
    const context = this.getUIContext().getHostContext();
    if (context === undefined || this.reminderBusy) return;
    this.reminderBusy = true;
    try {
      const settings = await loadHomeworkReminderSettings(getAIStorageContext(context));
      if (!this.alive) return;
      this.reminderSettings = settings;
      this.reminderReady = true;
      this.refreshHomeworkReminders();
    } catch {
      this.reminderNotice = '提醒设置读取失败，请返回后重试。';
    } finally {
      this.reminderBusy = false;
    }
  }

  private refreshHomeworkReminders(): void {
    if (!this.alive || !this.storageReady || !this.reminderReady) return;
    const context = this.getUIContext().getHostContext();
    if (context === undefined) return;
    const request = ++this.reminderSyncRevision;
    syncHomeworkReminders(getAIStorageContext(context), this.tasks, this.reminderSettings).then((notice: string) => {
      if (this.alive && request === this.reminderSyncRevision) this.reminderNotice = notice;
    });
  }

  private async updateHomeworkReminders(enabled: boolean, rules: HomeworkReminderRule[]): Promise<void> {
    if (!this.alive || !this.reminderReady || this.reminderBusy) return;
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
    if (context === undefined) return;
    this.reminderBusy = true;
    this.reminderSyncRevision++;
    this.reminderNotice = '';
    try {
      if (enabled && !this.reminderSettings.enabled && !await allowHomeworkNotifications(context)) {
        this.reminderNotice = '请在系统设置中允许应用通知，再开启截止通知。';
        return;
      }
      const settings: HomeworkReminderSettings = {
        enabled, rules: rules.slice().sort((a: HomeworkReminderRule, b: HomeworkReminderRule): number =>
          reminderHours(b) - reminderHours(a))
      };
      await saveHomeworkReminderSettings(getAIStorageContext(context), settings);
      this.reminderSettings = settings;
      this.refreshHomeworkReminders();
    } catch {
      this.reminderNotice = '提醒设置保存失败，请重试。';
    } finally {
      this.reminderBusy = false;
    }
  }

  focusScheduleToday(): void {
    return CourseActions.focusScheduleToday(this);
  }

  private closeSettings(): void {
    this.settingsRevealTarget = '';
    this.sheet = '';
    if (this.selectedTab === 3) prepareActiveSpeech();
    if (this.selectedTab === 1) this.focusScheduleToday();
  }

  private settingsVisible(): boolean {
    return !this.courseImporting && (this.sheet === 'settings' ||
      (this.settingsRevealTarget !== '' && this.sheet === this.settingsRevealTarget));
  }

  private closeKnowledgeLibrary(): void {
    if (this.sheet === 'knowledge-library') this.sheet = 'settings';
    this.knowledgeOpen = false;
    this.knowledgeCitation = undefined;
  }

  private openSettingsChild(event: ClickEvent, open: () => void): void {
    if (this.sheet !== 'settings') return;
    this.settingsRevealX = Math.max(0, event.windowX - this.pageWindowX);
    this.settingsRevealY = Math.max(0, event.windowY - this.pageWindowY);
    open();
    this.settingsRevealTarget = this.sheet === 'settings' ? '' : this.sheet;
  }

  private settingsChildTransition(): TransitionEffect {
    if (this.sheet !== this.settingsRevealTarget) return TransitionEffect.IDENTITY;
    return TransitionEffect.asymmetric(
      TransitionEffect.scale({ x: 0, y: 0, centerX: this.settingsRevealX, centerY: this.settingsRevealY })
        .animation({ duration: 280, curve: Curve.EaseOut }),
      TransitionEffect.scale({ x: 0, y: 0, centerX: this.settingsRevealX, centerY: this.settingsRevealY })
        .animation({ duration: 230, curve: Curve.EaseIn }))
  }

  applySchedule(schedule: CourseSchedule | undefined): void {
    return CourseActions.applySchedule(this, schedule);
  }

  onScheduleChanged(): void {
    const context = this.getUIContext().getHostContext();
    if (context === undefined) return;
    const entries: CourseScheduleEntry[] = this.courseEntries;
    if (entries.length > 0) {
      initializeKnowledgeLibrary(getAIStorageContext(context))
        .then(store => store.syncScheduleCourses(entries, false))
        .catch((error: Error) => console.warn('Knowledge sample placement failed: ' + error.message));
    }
    try {
      const snapshot = makeScheduleWidgetSnapshot(this.courseStartDate, this.courseTerm, this.courseEntries, this.courseTimetable);
      if (currentPlatform() === 'ios') {
        const revision = ++this.iosScheduleRevision;
        publishScheduleWidget(getAIStorageContext(context), snapshot, () => this.iosWidgetFailure(revision));
      } else {
        publishScheduleWidget(getAIStorageContext(context), snapshot);
      }
    } catch {
      console.warn('ScheduleWidget: timetable projection failed');
    }
  }

  private iosWidgetFailure(revision: number): void {
    if (this.alive && revision === this.iosScheduleRevision) {
      this.showNotice('桌面课表同步失败，组件可能仍显示旧课表，请稍后重新打开应用');
    }
  }

  private async refreshIOSSchedule(): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!this.alive || !this.storageReady || !this.repository || !context) return;
    const revision = ++this.iosScheduleRevision;

    const repository: StudyRepository = this.repository;
    try {
      const schedule = await repository.readSchedule();
      const snapshot = schedule === undefined ? emptyScheduleWidgetSnapshot() :
        makeScheduleWidgetSnapshot(schedule.startDate, schedule.academicTerm, schedule.entries,
          await repository.readCourseTimetable());
      if (!this.alive || revision !== this.iosScheduleRevision) return;
      publishScheduleWidget(getAIStorageContext(context), snapshot, () => this.iosWidgetFailure(revision));
    } catch { this.iosWidgetFailure(revision); }
  }

  private openWidgetSchedule(): void {
    if (!this.alive || !this.scheduleWidgetRequested) return;
    this.scheduleWidgetRequested = false;
    if (currentPlatform() === 'ios') {
      this.iosWidgetPending = true;
      this.resumeIOSWidget();
      return;
    }
    this.sheet = '';
    this.switchTab(1);
  }

  private cancelIOSWidget(): void {
    clearTimeout(this.iosWidgetTimer);
    this.iosWidgetPending = false;
    this.confirmWidgetExit = false;
  }

  private resumeIOSWidget(confirmed: boolean = false): void {

    if (!this.alive || !this.iosWidgetPending || !this.storageReady) return;
    clearTimeout(this.iosWidgetTimer);
    if (this.dataBusy || this.savingReply || this.savingKey ||
      (this.sheet === 'speech-settings' && speechConfigStore.isSaving())) {
      this.iosWidgetTimer = setTimeout(() => this.resumeIOSWidget(), 150);
      return;
    }
    if (!confirmed && (this.knowledgeOpen || this.courseImporting || this.wrongQuestionSubpage ||
      this.homeworkSyncRequested || this.completionScore || this.sheet === 'task' || this.sheet === 'ai-key' ||
      this.sheet === 'course-time' || this.sheet === 'speech-settings' || this.sheet === 'chaoxing')) {
      this.confirmWidgetExit = true;
      return;
    }
    this.cancelIOSWidget();
    this.knowledgeOpen = false;
    this.knowledgeCitation = undefined;
    this.deletionKind = '';
    this.deletionId = '';
    if (this.completionStage !== '') TaskActions.closeCompletion(this);
    if (this.sheet === 'ai-key') this.closeKeySheet();
    if (this.courseImporting) this.closeCourseImport().catch(() => this.showNotice('导入取消状态保存失败。'));
    if (this.homeworkSyncRequested) this.closeHomework(true).catch(() => this.showNotice('读取同步结果失败，请重试。'));
    this.settingsRevealTarget = '';
    this.sheet = '';
    if (this.selectedTab === 1) {
      this.focusScheduleToday();
      this.scheduleScroller.scrollEdge(Edge.Top);
    }
    this.switchTab(1);
    if (this.courseStartDate && AppStorage.get<boolean>('iosScheduleWidgetNextWeek')) {
      const focus = courseScheduleFocus(this.courseStartDate, Date.now() + 7 * 86400000);
      this.scheduleWeek = focus.week;
      this.selectedDay = focus.day;
    }
  }

  dailyCourses(date: string): DemoCourse[] {
    return CourseActions.dailyCourses(this, date);
  }

  openCourseTimes(): void {
    return CourseActions.openCourseTimes(this);
  }

  saveCourseTimes(value: CourseTimetable): Promise<void> {
    return CourseActions.saveCourseTimes(this, value);
  }

  selectedCourseDate(): string {
    return CourseActions.selectedCourseDate(this);
  }

  openCourseImport(): void {
    return CourseActions.openCourseImport(this);
  }

  handleCourseAction(id: string, open: boolean): Promise<void> {
    if (open && !isAIToolAllowed(aiConfigService.getActiveProfile(), 'open_course_import')) {
      this.showNotice('请在设置 → AI 工具权限中开启导入课表'); return Promise.resolve();
    }
    return CourseActions.handleCourseAction(this, id, open);
  }

  closeCourseImport(): Promise<void> {
    return CourseActions.closeCourseImport(this);
  }

  reportCourseImportIssue(text: string): void {
    return CourseActions.reportCourseImportIssue(this, text);
  }

  saveCourseImport(draft: CourseImportDraft, startDate: string): Promise<void> {
    if (this.courseActionId && !isAIToolAllowed(aiConfigService.getActiveProfile(), 'open_course_import')) {
      this.showNotice('导入课表权限已关闭，请重新授权后保存'); return Promise.resolve();
    }
    return CourseActions.saveCourseImport(this, draft, startDate);
  }

  requestClearSchedule(): void {
    return CourseActions.requestClearSchedule(this);
  }

  clearCourseSchedule(): Promise<void> {
    return CourseActions.clearCourseSchedule(this);
  }

  showNotice(text: string): void {
    clearTimeout(this.noticeTimer);
    this.notice = text;
    this.noticeTimer = setTimeout(() => {
      this.notice = '';
    }, 2600);
  }

  remainingTasks(): number {
    return TaskActions.remainingTasks(this);
  }

  toggleTask(id: string): Promise<void> {
    return TaskActions.toggleTask(this, id);
  }

  addManualTask(): Promise<void> {
    return TaskActions.addManualTask(this);
  }

  scrollChat(): void {
    clearTimeout(this.scrollTimer);
    this.scrollTimer = setTimeout(() => {
      if (this.alive && this.selectedTab === 3) {
        this.chatScroller.scrollEdge(Edge.Bottom);
      }
    }, 100);
  }

  updateChatStatus(): void {
    return AISettingsActions.updateChatStatus(this);
  }

  welcomeMessages(): DemoMessage[] {
    return AISettingsActions.welcomeMessages(this);
  }

  openKeySheet(): void {
    if (this.sheet !== 'settings') this.settingsRevealTarget = '';
    return AISettingsActions.openKeySheet(this);
  }

  closeKeySheet(): void {
    return AISettingsActions.closeKeySheet(this);
  }

  invalidateModelChoices(): void {
    return AISettingsActions.invalidateModelChoices(this);
  }

  clearAIConnection(): Promise<void> {
    return AISettingsActions.clearAIConnection(this);
  }

  discoverModels(): Promise<void> {
    return AISettingsActions.discoverModels(this);
  }

  selectModel(model: string): Promise<void> {
    return AISettingsActions.selectModel(this, model);
  }

  sendMessage(text: string, attachment?: ChatAttachment, onAccepted?: () => void, onVoiceAccepted?: (id: number) => void): Promise<void> {
    if (this.homeworkSyncRequested) { this.showNotice('作业同步进行中，请等待结果或取消同步');return Promise.resolve(); }
    if (attachment === undefined && isHomeworkSyncIntent(text)) {
      if(onVoiceAccepted===undefined){this.switchTab(3);this.inputText=text;}
      return this.beginHomeworkSync(text,onVoiceAccepted);
    }
    return ChatActions.sendMessage(this, text, attachment, onAccepted, onVoiceAccepted);
  }

  private async beginHomeworkSync(text: string, onVoiceAccepted?: (id: number) => void): Promise<void> {
    if (!isAIToolAllowed(aiConfigService.getActiveProfile(), 'open_homework_sync')) {
      this.showNotice('请在设置 → AI 工具权限中开启同步学习通作业'); return;
    }
    if (!this.canWrite() || this.repository === undefined || this.thinking || this.chatReadOnly) return;
    this.dataBusy = true;
    try {
    if ((await this.repository.readSchedule()) === undefined) { this.showNotice('请先导入本学期课表'); return; }
    const id: number = this.messageId + 1;
    await this.repository.appendUserMessage(this.sessionId,{id:id,role:'user',text:text,createdAt:Date.now()});
    this.homeworkSession = this.sessionId;
    this.homeworkUserId = id;
    onVoiceAccepted?.(id);
    this.homeworkRequestId = this.sessionId + ':' + id.toString();
    this.homeworkUserText = text;
    this.homeworkReplySaved = false;
    this.applyConversation(await this.repository.openSession(this.sessionId));
    this.inputText = '';
    this.thinking = true;
    this.homeworkSyncRequested = true;
    if(onVoiceAccepted===undefined)this.sheet = '';
    this.scrollChat();
    } catch { this.showNotice('同步请求未能保存，请重试。'); }
    finally { this.dataBusy = false; }
  }

  async beginHomeworkFromAgent(sessionId: string,userId: number,generation: number,text: string,voiceOrigin: boolean = false): Promise<void> {
    if (!isAIToolAllowed(aiConfigService.getActiveProfile(), 'open_homework_sync')) throw new Error('同步作业权限已关闭');
    if (!this.alive || generation!==this.turnGeneration || sessionId!==this.sessionId || !this.repository) return;
    this.thinking=true;
    this.homeworkSession=sessionId;
    this.homeworkUserId=userId;
    this.homeworkRequestId=sessionId+':'+userId.toString();
    this.homeworkUserText=text;
    this.homeworkReplySaved=false;
    this.homeworkSyncRequested=true;
    if(!voiceOrigin){this.sheet='';this.switchTab(3);}
    this.scrollChat();
  }

  private finishHomeworkSync(text: string, requestId: string = this.homeworkRequestId): Promise<void> {
    const next: Promise<void> = this.homeworkFinishQueue.then(() => this.persistHomeworkSync(text,requestId));
    this.homeworkFinishQueue = next.catch(() => {});
    return next;
  }

  private async persistHomeworkSync(text: string, requestId: string): Promise<void> {
    if (!requestId || requestId !== this.homeworkRequestId || this.repository === undefined || this.homeworkUserId === 0) return;
    const session: string = this.homeworkSession;
    const id: number = this.homeworkUserId;
    if (this.homeworkReplySaved) await this.repository.updateHomeworkReply(session,id,text);
    else await this.repository.completeTurn(session,id,{id:id+1,role:'assistant',text:text,createdAt:Date.now()},true,0,false);
    if (requestId !== this.homeworkRequestId) return;
    this.homeworkReplySaved = true;
    this.tasks = await this.repository.listTasks();
    if (session === this.sessionId) this.applyConversation(await this.repository.openSession(session));
    await this.refreshSessions();
  }

  private async closeHomework(openingSchedule: boolean = false): Promise<void> {
    const closingId: string = this.homeworkRequestId;
    const wasSync: boolean = this.homeworkSyncRequested;
    this.sheet = wasSync ? '' : 'settings';
    this.homeworkSyncRequested=false;
    this.thinking=false;
    if (!wasSync) return;
    if (openingSchedule) this.widgetCancelledSync = closingId;
    else this.switchTab(3);
    let settled: boolean = false;
    try {
      await this.homeworkFinishQueue;
      if (this.homeworkRequestId !== closingId) return;
      if (!this.homeworkReplySaved) await this.finishHomeworkSync('学习通同步已结束或取消；已保存的课程结果保留。',closingId);
      settled = true;
    } finally {

      if ((settled || openingSchedule) && this.homeworkRequestId === closingId) {
        this.homeworkRequestId = '';
        this.homeworkUserId = 0;
        this.homeworkReplySaved = false;
      }
      if (this.widgetCancelledSync === closingId) this.widgetCancelledSync = '';
    }
    if (this.repository !== undefined) this.tasks = await this.repository.listTasks();
  }

  private async receiveHomeworkResult(requestId: string,text: string,needsLogin: boolean): Promise<void> {
    if (requestId === this.widgetCancelledSync || requestId !== this.homeworkRequestId) return;
    try {
      await this.finishHomeworkSync(text,requestId);
      if (requestId===this.homeworkRequestId && !needsLogin) { this.homeworkSyncRequested=false;this.thinking=false; }
      this.scrollChat();
    } catch {
      if (requestId===this.homeworkRequestId) { this.homeworkSyncRequested=false;this.thinking=false; }
      this.showNotice('同步结果消息保存失败，请重试读取。');
    }
  }

  finishReply(sessionId: string, userId: number, generation: number, text: string,
    success: boolean, stage: number, pending: boolean, importCallId: string = ''): void {
    return ChatActions.finishReply(this, sessionId, userId, generation, text, success, stage, pending, importCallId);
  }

  saveReply(value: PendingStudyReply): Promise<void> {
    return ChatActions.saveReply(this, value);
  }

  confirmTask(): Promise<void> {
    return TaskActions.confirmTask(this);
  }

  stopActiveTurn(): Promise<void> {
    return ChatActions.stopActiveTurn(this);
  }

  newConversation(): Promise<void> {
    if (this.homeworkSyncRequested) { this.showNotice('请先等待作业同步完成或取消同步');return Promise.resolve(); }
    return ConversationActions.newConversation(this);
  }
  private async studyWrongQuestion(question: WrongQuestion, analysis: string): Promise<boolean> {
    if(this.homeworkSyncRequested||!aiConfigService.getActiveProfile()?.supportsToolCalling){this.showNotice('请等待当前任务结束，并在学伴设置中开启模型工具调用');return false;}
    try {
      const prompt: string = wrongQuestionFocusedPrompt(question,analysis);
      if(!await ConversationActions.newFocusedLearning(this,prompt,'deep'))return false;
      this.sendMessage(prompt);
      return true;
    } catch(error) {this.showNotice((error as Error).message);return false;}
  }

  openHistory(): Promise<void> {
    return ConversationActions.openHistory(this);
  }

  openConversation(id: string): Promise<void> {
    return ConversationActions.openConversation(this, id);
  }

  loadOlderMessages(): Promise<void> {
    return ConversationActions.loadOlderMessages(this);
  }

  requestDeleteSession(id: string): void {
    return ConversationActions.requestDeleteSession(this, id);
  }

  deleteConversation(id: string): Promise<void> {
    return ConversationActions.deleteConversation(this, id);
  }

  resetDemo(): Promise<void> {
    return TaskActions.resetDemo(this);
  }

  openEditTask(task: DemoTask): void {
    return TaskActions.openEditTask(this, task);
  }

  requestDeleteTask(): void {
    return TaskActions.requestDeleteTask(this);
  }

  private confirmDeletion(): void {
    const kind: string = this.deletionKind;
    const id: string = this.deletionId;
    this.deletionKind = '';
    this.deletionId = '';
    if (kind === 'session') {
      this.deleteConversation(id);
    } else if (kind === 'task' && id === this.editingTaskId) {
      this.deleteTask();
    } else if (kind === 'schedule') {
      this.clearCourseSchedule();
    } else if (kind === 'all-tasks') {
      TaskActions.clearAllTasks(this);
    }
  }

  deleteTask(): Promise<void> {
    return TaskActions.deleteTask(this);
  }

  clearTaskDraft(): void {
    return TaskActions.clearTaskDraft(this);
  }

  openCourse(course: DemoCourse): void {
    return TaskActions.openCourse(this, course);
  }

  openTaskSheet(): void {
    return TaskActions.openTaskSheet(this);
  }

  cancelTask(): Promise<void> {
    return TaskActions.cancelTask(this);
  }

  @Builder
  homeworkAgentCard() {
    if (this.homeworkSyncRequested) {
      ChaoxingConnectionScreen({repository:this.repository,syncRequested:true,inlineMode:true,
        requestId:this.homeworkRequestId,userText:this.homeworkUserText,
        onConnectionChange:(connected: boolean) => { this.chaoxingStatus=connected ? 1 : 0; },
        onResult:(requestId: string,text: string,needsLogin: boolean) => {
          this.receiveHomeworkResult(requestId,text,needsLogin);
        },
        onClose:() => { this.closeHomework().catch(() => this.showNotice('读取同步结果失败，请重试。')); }})
    }
  }

  private bottomNavigationOffset(): number {
    if (currentPlatform() !== 'android' || this.pageHeightVp <= 0 || this.androidWindowHeightVp <= 0) {
      return 0;
    }
    // RESIZE shrinks only the page. Keep navigation at the full window bottom,
    // underneath the keyboard, instead of placing it above the keyboard.
    return Math.max(0, this.androidWindowHeightVp - this.pageHeightVp);
  }

  private canSwipeTabs(): boolean {
    return this.storageReady && !this.wrongQuestionSubpage && !this.courseImporting && !this.homeworkSyncRequested &&
      this.sheet === '' && this.deletionKind === '' && this.completionStage === '' && this.notice === '' &&
      this.bottomNavigationOffset() === 0;
  }

  private swipeMainTabs(offset: number): void {
    if (!this.canSwipeTabs() || Math.abs(offset) < 52) return;
    const index: number = MAIN_TAB_ORDER.indexOf(this.selectedTab) + (offset < 0 ? 1 : -1);
    if (index >= 0 && index < MAIN_TAB_ORDER.length) this.mainTabSwiper.changeIndex(index, true);
  }

  private beginBottomDrag(): boolean {
    if (!this.canSwipeTabs() || this.mainTabWidth <= 0 || !this.mainTabSwiper.startFakeDrag()) return false;
    this.bottomDragPosition = MAIN_TAB_ORDER.indexOf(this.selectedTab);
    return true;
  }

  private previewBottomDrag(position: number): void {

    this.mainTabSwiper.fakeDragBy((this.bottomDragPosition - position) * this.mainTabWidth);
    this.bottomDragPosition = position;
  }

  private endBottomDrag(index: number): void {
    this.mainTabSwiper.stopFakeDrag();
    if (index >= 0 && index < MAIN_TAB_ORDER.length) this.mainTabSwiper.changeIndex(index, true);
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      ForEach(this.knowledgeCaptures, (request: KnowledgeCaptureRequest) => {
        Column() {
          KnowledgePdfPane({
            base64: request.base64, format: request.format, page: request.page,
            extract: false, capture: true, captureId: request.id,
            onCaptured: (id: number, base64: string) => this.finishKnowledgeCapture(id, base64)
          })
        }
        .width('100%').height(1).position({ x: 0, y: 0 })
        .hitTestBehavior(HitTestMode.None).accessibilityLevel('no-hide-descendants')
      }, (request: KnowledgeCaptureRequest): string => request.id.toString())
      Column() {
        if (!this.wrongQuestionSubpage) {
          AppHeader({
            settingsOpen: this.settingsVisible(),
            onSettings: () => {
              this.rootBack.reset();
              pauseVisibleVoiceChat();
              cancelActiveSpeech();
              this.inputController.stopEditing();
              this.settingsRevealTarget = '';
              this.sheet = 'settings';
            }
          })
          .gesture(PanGesture({ fingers: 1, direction: PanDirection.Horizontal, distance: 20 })
            .onActionEnd((event: GestureEvent) => this.swipeMainTabs(event.offsetX)))
        }
        if (!this.storageReady) {
          Column({ space: 6 }) {
            Text(this.storageError || '正在读取本机记录…')
              .fontSize(11)
              .fontColor(StudyColors.orange)
            if (this.storageError.length > 0) {
              Button(this.pendingReply === undefined ? '重试读取' : '重试保存', { type: ButtonType.Normal })
                .fontSize(11)
                .height(30)
                .enabled(!this.dataBusy)
                .onClick(() => { this.retryStorage(); })
            }
          }
          .width('100%')
          .padding(8)
        }

        Swiper(this.mainTabSwiper) {
          Column() {
            ChatScreen({
              onKnowledgeCitation: (citation: KnowledgeCitation) => { pauseVisibleVoiceChat();this.knowledgeCitation=citation;this.knowledgeOpen=true; },
              chatMode: this.chatMode,
              onChangeMode: (mode: string) => { ConversationActions.switchChatMode(this, mode); },
              active: this.voiceChatPageVisible(),
              isVoicePageVisible: () => this.voiceChatPageVisible(),
              messages: this.$messages,
              inputText: this.$inputText,
              thinking: this.thinking && !this.homeworkSyncRequested,
              pendingTask: this.pendingTask,
              courseTitles: this.courseEntries.map((entry: CourseScheduleEntry): string => entry.title),
              conversationId: this.sessionId,
              busy: !this.storageReady || this.dataBusy || this.savingReply || this.homeworkSyncRequested,
              homeworkContent: (): void => { this.homeworkAgentCard(); },
              hasOlder: this.hasOlder,
              readOnly: this.chatReadOnly,
              statusText: this.chatStatus,
              modelName: this.cloudConfigured && this.sessionModelName.length > 0 ? this.sessionModelName : '无连接模型',
              chatScroller: this.chatScroller,
              inputController: this.inputController,
              onSendMessage: (text: string, attachment?: ChatAttachment, onAccepted?: () => void) =>
                this.sendMessage(text, attachment, onAccepted),
              onVoiceSend: (text: string, accepted: (id: number) => void) => {
                if(!this.voiceChatPageVisible()||!voiceAppIsForeground())return Promise.resolve();
                return this.sendMessage(text,undefined,undefined,accepted);
              },
              onNewConversation: () => this.newConversation(),
              onConfirmTask: () => this.confirmTask(),
              onCancelTask: () => this.cancelTask(),
              onOpenHistory: () => { this.openHistory(); },
              onLoadOlder: () => { this.loadOlderMessages(); },
              onImportAction: (id: string, open: boolean) => { this.handleCourseAction(id, open); }
            })
          }
          .width('100%')
          .height('100%')
          Column() {
            ScheduleScreen({
              startDate: this.courseStartDate,
              entries: this.courseEntries,
              today: this.todayDate,
              timetable: this.courseTimetable,
              gridScroller: this.scheduleScroller,
              canClear: this.storageReady && !this.dataBusy && !this.savingReply && this.courseStartDate.length > 0,
              selectedWeek: this.$scheduleWeek,
              selectedDay: this.$selectedDay,
              onOpenCourse: (course: DemoCourse) => this.openCourse(course),
              onImport: () => this.openCourseImport(),
              onClearSchedule: () => this.requestClearSchedule()
            })
          }
          .width('100%')
          .height('100%')
          Scroll(this.taskScroller) {
            TasksScreen({
              tasks: this.tasks,
              taskFilter: this.taskFilter,
              onSelectFilter: (filter: number) => { this.taskFilter = filter; },
              onToggleTask: (id: string) => this.toggleTask(id),
              onAddTask: () => this.openTaskSheet(),
              onClearTasks: () => { if (this.canWrite() && this.tasks.length>0) this.deletionKind='all-tasks'; },
              onEditTask: (task: DemoTask) => this.openEditTask(task),
              onSendMessage: (text: string) => this.sendMessage(text)
            })
          }
          .width('100%')
          .height('100%')
          .align(Alignment.Top)
          .scrollBar(BarState.Off)
          Column() {
            if (this.storageReady && (this.selectedTab === 4 || !this.wrongQuestionSubpage)) {
              WrongQuestionsScreen({store:this.notebookStore,active:this.selectedTab===4,
                onStudy:(question: WrongQuestion,analysis: string): Promise<boolean>=>this.studyWrongQuestion(question,analysis),
                onSubpage:(value: boolean)=>{if(value!==this.wrongQuestionSubpage)this.rootBack.reset();this.wrongQuestionSubpage=value;},
                onBindBack:(handler: (() => boolean)|undefined)=>{this.wrongQuestionBack=handler;}})
                .layoutWeight(1)
            }
          }
          .width('100%')
          .height('100%')
        }
        .width('100%')
        .layoutWeight(1)
        .index(MAIN_TAB_ORDER.indexOf(this.selectedTab))
        .onAreaChange((_previous: Area, area: Area) => { this.mainTabWidth = Number(area.width); })
        .indicator(false)
        .loop(false)
        .duration(240)
        .curve(Curve.EaseOut)
        .disableSwipe(!this.canSwipeTabs())
        .onChange((index: number) => {
          const tab: number = MAIN_TAB_ORDER[index];
          if (tab !== this.selectedTab) this.switchTab(tab);
        })
      }
      .width('100%')
      .height('100%')
      .padding({ bottom: this.wrongQuestionSubpage || this.iosKeyboardShown || this.bottomNavigationOffset() > 0 ? 0 : 78 })
      .backgroundColor(StudyColors.paper)
      if (!this.wrongQuestionSubpage && !this.iosKeyboardShown) {
        BottomNavigation({
          selectedTab: this.selectedTab,
          dragEnabled: this.canSwipeTabs(),
          onSelect: (tab: number) => this.switchTab(tab),
          onTabDragStart: () => this.beginBottomDrag(),
          onTabDragPosition: (position: number) => this.previewBottomDrag(position),
          onTabDragEnd: (index: number) => this.endBottomDrag(index)
        })
        .translate({ y: this.bottomNavigationOffset() })
      }
      if (this.settingsVisible()) {
        SettingsScreen({ busy: !this.storageReady || this.dataBusy || this.savingReply,
          chaoxingStatus: this.chaoxingStatus,
          onClose: () => this.closeSettings(),
          onEditTimes: (event: ClickEvent) => this.openSettingsChild(event, () => this.openCourseTimes()),
          onConfigureAI: (event: ClickEvent) => this.openSettingsChild(event, () => this.openKeySheet()),
          onConfigureTools: (event: ClickEvent) => this.openSettingsChild(event, () => { this.sheet = 'ai-tools'; }),
          onConfigureSpeech: (event: ClickEvent) => this.openSettingsChild(event, () => { this.sheet = 'speech-settings'; }),
          onHomeworkReminders: (event: ClickEvent) => this.openSettingsChild(event, () => {
            this.sheet = 'homework-reminders';
            if (!this.reminderReady) this.initializeHomeworkReminders();
          }),
          onKnowledgeLibrary: (event: ClickEvent) => this.openSettingsChild(event, () => {
            this.knowledgeCitation = undefined;
            this.sheet = 'knowledge-library';
          }),
          onConnectChaoxing: (event: ClickEvent) => this.openSettingsChild(event, () => {
            this.homeworkSyncRequested = false;
            this.sheet = 'chaoxing';
          }) })
        .hitTestBehavior(this.sheet === 'settings' ? HitTestMode.Default : HitTestMode.Block)
        .transition(TransitionEffect.asymmetric(
          TransitionEffect.move(TransitionEdge.BOTTOM).animation({ duration: 280, curve: Curve.EaseOut }),
          TransitionEffect.move(TransitionEdge.BOTTOM).animation({ duration: 240, curve: Curve.EaseIn })))
      }
      if (this.knowledgeOpen || this.sheet === 'knowledge-library') {
        KnowledgeLibraryScreen({courseEntries:this.courseEntries,citation:this.knowledgeCitation,
          onClose:()=>this.closeKnowledgeLibrary(),
          onBackHandler:(handler:(()=>boolean)|undefined)=>{this.knowledgeBack=handler;}})
        .transition(this.sheet === 'knowledge-library' ? this.settingsChildTransition() :
          TransitionEffect.move(TransitionEdge.END).animation({ duration: 250, curve: Curve.EaseOut }))
      } else if (this.courseImporting) {
        CourseImportScreen({
          taskCommitId: this.courseCommitId,
          replacing: this.courseStartDate.length > 0, saving: this.dataBusy,
          saveError: this.courseImportError, backRequest: this.courseBackRequest,
          onClose: () => { this.closeCourseImport(); },
          onIssue: (text: string) => { this.reportCourseImportIssue(text); },
          onSave: (draft: CourseImportDraft, date: string) => { this.saveCourseImport(draft, date); }
        })
        .transition(TransitionEffect.asymmetric(
          TransitionEffect.move(TransitionEdge.TOP).animation({ duration: 260, curve: Curve.EaseOut }),
          TransitionEffect.IDENTITY))
      } else if (this.sheet === 'chaoxing') {
        ChaoxingConnectionScreen({ repository:this.repository,syncRequested:this.homeworkSyncRequested,
          requestId:this.homeworkRequestId,userText:this.homeworkUserText,
          onConnectionChange:(connected: boolean) => { this.chaoxingStatus = connected ? 1 : 0; },
          onResult:(requestId: string,text: string,_needsLogin: boolean) => { this.finishHomeworkSync(text,requestId).catch(() => this.showNotice('作业已保存，结果消息保存失败，请重试读取。')); },
          onClose:() => { this.closeHomework().catch(() => this.showNotice('读取同步结果失败，请重试。')); } })
        .transition(this.settingsChildTransition())
      } else if (this.sheet === 'speech-settings') {
        SpeechSettingsSheet({ courseTitles: this.courseEntries.map((entry: CourseScheduleEntry): string => entry.title),
          onClose: () => { this.sheet = 'settings'; } })
        .transition(this.settingsChildTransition())
      } else if (this.sheet === 'homework-reminders') {
        HomeworkReminderScreen({
          settings: this.reminderSettings, busy: this.reminderBusy || !this.reminderReady,
          notice: this.reminderNotice, onClose: () => { this.sheet = 'settings'; },
          onToggle: () => this.updateHomeworkReminders(!this.reminderSettings.enabled, this.reminderSettings.rules),
          onAdd: (rule: HomeworkReminderRule) =>
            this.updateHomeworkReminders(this.reminderSettings.enabled, this.reminderSettings.rules.concat([rule])),
          onRemove: (hours: number) => this.updateHomeworkReminders(this.reminderSettings.enabled,
            this.reminderSettings.rules.filter((rule: HomeworkReminderRule): boolean => reminderHours(rule) !== hours))
        }).transition(this.settingsChildTransition())
      } else if (this.sheet === 'course-time') {
        CourseTimeSheet({ timetable: this.courseTimetable, busy: this.dataBusy, saveError: this.courseTimeError,
          onClose: () => { if (!this.dataBusy) this.sheet = 'settings'; },
          onSave: (value: CourseTimetable) => { this.saveCourseTimes(value); } })
        .transition(this.settingsChildTransition())
      } else if (this.sheet === 'ai-tools') {
        AIToolSettingsSheet({ connection: this.aiConnection, onClose: () => { this.sheet = 'settings'; },
          onChanged: () => {
            this.courseTools = aiConfigService.getActiveProfile()?.supportsToolCalling === true;
            this.updateChatStatus();
          } })
        .transition(this.settingsChildTransition())
      } else if (this.sheet === 'ai-key') {
        AIKeySheet({
          draft: this.$keyDraft, urlDraft: this.$urlDraft, modelFilter: this.$modelFilter,
          saving: this.savingKey, fetching: this.fetchingModels, models: this.modelChoices,
          activeModel: this.activeModelName, errorText: this.keyError,
          testing: this.testingConnection, testMessage: this.connectionTestMessage,
          testSucceeded: this.connectionTestSucceeded,
          onTest: () => { AISettingsActions.testConnection(this); },
          onDiscover: () => { this.discoverModels(); }, onSelect: (model: string) => { this.selectModel(model); },
          onDraftChange: () => this.invalidateModelChoices(), onClose: () => this.closeKeySheet(),
          onClear: () => { this.clearAIConnection(); }
        })
        .transition(this.settingsChildTransition())
      } else if (this.sheet === 'history') {
        Column() {}
          .width('100%').height('100%').backgroundColor('#6620332B')
          .onClick(() => { this.sheet = ''; })
          .transition(TransitionEffect.OPACITY.animation({ duration: 240, curve: Curve.EaseOut }))
        ConversationHistorySheet({
          sessions: this.sessions,
          activeId: this.sessionId,
          busy: this.dataBusy,
          onOpen: (id: string) => { this.openConversation(id); },
          onDelete: (id: string) => this.requestDeleteSession(id),
          onClose: () => { this.sheet = ''; }
        })
        .width('85%').constraintSize({ maxWidth: 350 }).height('100%')
        .position({ x: 0, y: 0 })
        .hitTestBehavior(HitTestMode.Default)
        .transition(TransitionEffect.move(TransitionEdge.START).animation({ duration: 240, curve: Curve.EaseOut }))
      } else if (this.sheet !== '' && this.sheet !== 'settings') {
        BottomSheet({
          sheet: this.$sheet,
          draftTitle: this.$draftTitle,
          draftCourse: this.$draftCourse,
          draftDeadline: this.$draftDeadline,
          draftPublished: this.$draftPublished,draftStatus:this.$draftStatus,draftScore:this.$draftScore,
          originalTaskStatus:this.tasks.find((task: DemoTask) => task.id===this.editingTaskId)?.status || 'pending',
          hasScore:this.tasks.find((task: DemoTask) => task.id===this.editingTaskId)?.score!==undefined,
          editingTask: this.editingTaskId.length > 0,
          busy: this.dataBusy || !this.storageReady,
          activeCourse: this.activeCourse,
          cloudMode: this.cloudConfigured,
          days: ['一', '二', '三', '四', '五', '六', '日'],
          draftController: this.draftController,
          onResetDemo: () => this.resetDemo(),
          onAddTask: () => this.addManualTask(),
          onShowNotice: (text: string) => this.showNotice(text),
          onDeleteTask: () => this.requestDeleteTask(),
          onCompleteTask: () => this.toggleTask(this.editingTaskId)
        })
        .transition(this.sheet === 'task' && this.editingTaskId.length === 0 ?
          TransitionEffect.asymmetric(
            TransitionEffect.move(TransitionEdge.BOTTOM).animation({ duration: 260, curve: Curve.EaseOut }),
            TransitionEffect.IDENTITY) : TransitionEffect.IDENTITY)
      }
      if (this.completionStage!=='') {
        TaskCompletionDialog({score:this.$completionScore,busy:this.dataBusy,
          onCancel:() => TaskActions.closeCompletion(this),
          onGrade:() => { TaskActions.gradeTask(this); }})
      }
      if (this.deletionKind !== '') {
        DeletionConfirmation({
          title: this.deletionKind === 'schedule' ? '清空已导入课表？' :
            this.deletionKind === 'all-tasks' ? '清空全部作业？' :
            this.deletionKind === 'task' ? '删除这项作业？' : '删除这段会话？',
          description: this.deletionKind === 'schedule' ?
            '会删除本机当前课表和开学日期，清空后需重新导入。作业、历史会话和模型配置不受影响。' :
            this.deletionKind === 'all-tasks' ? '会删除全部 '+this.tasks.length.toString()+' 项作业，包括所有分类中的手工和学习通作业。无法撤销；课表、历史会话和连接设置保留，学习通作业下次同步可重新导入。' :
            this.deletionKind === 'task' ? '本机记录删除后无法恢复，不会删除相关历史会话。学习通作业下次同步可重新导入。' :
              '会同时删除该会话的本机消息，无法恢复。作业与模型密钥不受影响。',
          confirmLabel: this.deletionKind === 'schedule' || this.deletionKind==='all-tasks' ? '确认清空' : '删除',
          onCancel: () => {
            this.deletionKind = '';
            this.deletionId = '';
          },
          onConfirm: () => this.confirmDeletion()
        })
      }
      if (this.confirmWidgetExit) {
        DeletionConfirmation({
          title: '离开当前页面并查看课表？',
          description: '未保存的编辑会丢失，正在进行的导入或同步会取消。已保存的数据会保留。',
          confirmLabel: '查看课表',
          onCancel: () => this.cancelIOSWidget(),
          onConfirm: () => this.resumeIOSWidget(true)
        })
      }
      if (this.notice !== '' && this.deletionKind === '') {
        Text(this.notice)
          .fontSize(12)
          .fontColor('#FFFDF8')
          .padding({ left: 18, right: 18, top: 12, bottom: 12 })
          .backgroundColor(StudyColors.forest)
          .borderRadius(14)
          .constraintSize({ maxWidth: '86%' })
          .margin({ bottom: 88 })
      }
    }
    .width('100%')
    .height('100%')
    .padding({ top: this.iosTopInset })
    .onAreaChange((_previous: Area, area: Area) => {
      this.pageWindowX = Number(area.globalPosition.x);
      this.pageWindowY = Number(area.globalPosition.y);
      if (currentPlatform() === 'android') {
        this.pageHeightVp = Number(area.height);
        console.info('StudyHelperKeyboard: pageWidthVp=' + area.width.toString() +
          ' pageHeightVp=' + area.height.toString());
      }
    })
  }
}
