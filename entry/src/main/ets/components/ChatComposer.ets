import { StudyColors } from '../theme/StudyTheme';
import { SpeechSession } from '../services/SpeechSession';
import { nativeSpeechDependencies } from '../services/NativeSpeechDependencies';
import { speechConfigStore } from '../services/SpeechConfigStore';
import { getAIStorageContext } from '../services/AIStartupService';
import { registerSpeechCancellation, registerSpeechPreparation, voiceChatOwnsModel } from '../services/SpeechLifecycle';
import { prepareLocalSpeech, releaseLocalSpeech } from '../services/NativeSpeechLoader';
import { SpeechCloudConfig, SpeechMode, SpeechViewState } from '../models/SpeechModels';
import { appendSpeechDraft, replaceSpeechSelection } from '../services/SpeechProtocol';
import { readSpeechHotwords } from '../services/SpeechHotwordStore';
import { activeSpeechHotwords } from '../services/SpeechHotwords';
import { readDefaultSpeechMode } from '../services/SpeechRecordingPreferences';
import { localSpeechModelStore } from '../services/LocalSpeechModelStore';
import { LocalSpeechModelCard } from './LocalSpeechModelCard';
import { SpeechTranscriptPreview } from './SpeechTranscriptPreview';
import { currentPlatform } from '../services/CurrentPlatform';
import { IconButton } from './IconButton';
import { ChatAttachmentBadge } from './ChatAttachmentBadge';
import { ChatAttachment, validateChatAttachment } from '../services/ChatAttachment';
import { pickChatAttachment } from '../services/NativeChatAttachment';

@Component
export struct ChatComposer {
  @Link inputText: string;
  @Prop @Watch('voiceModeChanged') voiceActive: boolean = false;
  @Prop voiceStatus: string = '';
  @Prop voiceNotice: string = '';
  onToggleVoice: () => void = () => {};
  onSpeechInputLevel: (level: number) => void = () => {};
  private voiceModeChanged():void { this.closeModePicker(); }
  private voiceEntry():boolean {
    return !this.speechActive()&&this.inputText.trim().length===0&&this.attachment===undefined;
  }
  @Prop @Watch('updateActivePage') active: boolean = true;
  @Prop courseTitles: string[] = [];
  @Prop modelName: string = '';
  @Prop @Watch('closeModePicker') chatMode: string = 'regular';
  onChangeMode: (mode: string) => void = () => {};
  @State private modePickerOpen: boolean = false;
  @Prop @Watch('stopWhenUnavailable') busy: boolean = false;
  @Prop @Watch('stopWhenUnavailable') thinking: boolean = false;
  @Prop @Watch('stopWhenUnavailable') readOnly: boolean = false;
  @Prop @Watch('resetSpeech') conversationId: string = '';
  controller: TextAreaController = new TextAreaController();
  onSend: (text: string, attachment?: ChatAttachment, onAccepted?: () => void) => void = () => {};
  @State private attachment: ChatAttachment | undefined = undefined;
  @State private pickingAttachment: boolean = false;
  @State private attachmentError: string = '';
  @State private phase: string = 'idle';
  @State private seconds: number = 0;
  @State private mode: SpeechMode = 'system';
  @State private notice: string = '';
  @State private needsLocalModel: boolean = false;
  @State private pendingTranscript: string = '';
  @State private liveTranscript: string = '';
  @State private candidates: string[] = [];
  @State private selectionStart: number = 0;
  @State private selectionEnd: number = 0;
  private session: SpeechSession | undefined = undefined;
  private unregister: (() => void) | undefined = undefined;
  private generation: number = 0;
  private alive: boolean = false;
  private draftTailTimer: number = -1;
  private draftCursorRevision: number = 0;
  private unregisterPreparation: (() => void) | undefined = undefined;

  aboutToAppear(): void {
    this.alive = true;
    this.unregisterPreparation = registerSpeechPreparation(() => this.prepareLocalModel(), () => this.releaseModel());
    this.prepareLocalModel();
  }
  aboutToDisappear(): void {
    this.alive = false;
    clearTimeout(this.draftTailTimer);
    this.cancelSpeech();
    this.releaseModel();
    this.unregisterPreparation?.();
    this.unregisterPreparation = undefined;
  }

  private async prepareLocalModel(): Promise<void> {
    const context = this.getUIContext().getHostContext();


    if (context === undefined || !this.alive || !this.active || this.readOnly || voiceChatOwnsModel()) return;
    const generation: number = this.generation;
    const storageContext = getAIStorageContext(context);
    try {


      if (await readDefaultSpeechMode(storageContext) !== 'system') return;


      if (!await localSpeechModelStore.ready(storageContext)) return;


      if (!this.alive || !this.active || generation !== this.generation) return;
      await prepareLocalSpeech(currentPlatform(), localSpeechModelStore.directory(storageContext));
    } catch {
      // Recording retries initialization and reports any engine error on demand.
    }
  }

  private releaseModel(): void {
    this.generation += 1;
    if(!voiceChatOwnsModel())releaseLocalSpeech().catch(() => { console.warn('LocalSpeech model release failed'); });
  }

  private updateActivePage(): void {


    if (!this.active) this.closeModePicker();


    if (this.active) this.prepareLocalModel();
    else { this.cancelSpeech(); this.releaseModel(); }
  }

  private closeModePicker(): void { this.modePickerOpen = false; }

  private speechActive(): boolean {
    return ['preparing', 'permission', 'starting', 'listening', 'recognizing'].includes(this.phase);
  }
  private canStart(): boolean {
    return !this.voiceActive && this.active && !this.busy && !this.thinking && !this.readOnly && !this.pickingAttachment && this.pendingTranscript.length === 0;
  }
  private canSend(): boolean {
    return this.canStart() && !this.speechActive() &&
      (this.inputText.trim().length > 0 || this.attachment !== undefined);
  }

  private async selectAttachment(): Promise<void> {


    if (this.chatMode !== 'regular') { this.attachmentError = '考前复习和深度学习暂仅支持文字和语音输入；图片或文件可切回常规聊天发送。'; return; }


    if (!this.canStart() || this.speechActive()) return;
    const context = this.getUIContext().getHostContext();


    if (context === undefined) {
      this.attachmentError = '暂时无法打开文件选择器';
      return;
    }
    const sessionId: string = this.conversationId;
    this.controller.stopEditing();
    this.pickingAttachment = true;
    this.attachmentError = '';
    try {
      const file = await pickChatAttachment(context,currentPlatform());


      if (file !== null && this.alive && this.conversationId === sessionId && !this.readOnly) {
        this.attachment = validateChatAttachment(file.name, file.text, file.base64);
      }
    } catch (error) {


      if (this.alive && this.conversationId === sessionId) {
        const message: string = (error as Error).message || '';
        this.attachmentError = /^(附件|请选|无法打开|无法读取|系统没有|已有文件)/.test(message) ?
          message : '无法读取附件，请重新选择文件';
      }
    } finally {


      if (this.alive) this.pickingAttachment = false;
    }
  }

  private sendDraft(): void {


    if (!this.canSend()) return;
    const attachment: ChatAttachment | undefined = this.attachment;
    this.onSend(this.inputText, attachment, () => {


      if (this.alive && this.attachment === attachment) this.attachment = undefined;


      if (this.alive) this.attachmentError = '';
    });
  }

  private stopWhenUnavailable(): void {


    if ((this.busy || this.thinking || this.readOnly) && this.speechActive()) this.cancelSpeech();


    if (this.readOnly) this.releaseModel();
  }

  private resetSpeech(): void {
    this.closeModePicker();
    this.cancelSpeech();
    this.pendingTranscript = ''; this.candidates = [];
    this.selectionStart = 0; this.selectionEnd = 0;
    this.attachment = undefined;
    this.attachmentError = '';
    this.prepareLocalModel();
  }

  private cancelSpeech(): void {
    this.generation += 1;
    this.session?.cancel();
    this.unregister?.(); this.unregister = undefined;
    this.needsLocalModel = false;
    this.phase = 'idle'; this.notice = ''; this.liveTranscript = '';
  }

  private onSpeechState(state: SpeechViewState): void {


    if (!this.alive) return;
    this.phase = state.phase; this.seconds = state.seconds; this.notice = state.error;

    this.liveTranscript = state.text;


    if (!this.speechActive()) {
      this.unregister?.(); this.unregister = undefined;
    }


    if (state.phase === 'done') {
      this.pendingTranscript = state.text;
      this.appendTranscript();
    }
  }

  private async startSpeech(): Promise<void> {


    if (!this.canStart() || this.speechActive()) return;
    const context = this.getUIContext().getHostContext();


    if (context === undefined) { this.notice = '语音识别暂不可用，请重试'; return; }
    const storageContext = getAIStorageContext(context);
    const token: number = ++this.generation;
    this.controller.stopEditing();
    this.needsLocalModel = false;
    this.phase = 'preparing'; this.notice = ''; this.liveTranscript = '';
    this.unregister = registerSpeechCancellation(() => this.cancelSpeech());


    if (this.session === undefined) {
      this.session = new SpeechSession(nativeSpeechDependencies(storageContext),
        (state: SpeechViewState) => this.onSpeechState(state),
        (level: number) => this.onSpeechInputLevel(level));
    }
    try {
      const mode: SpeechMode = await readDefaultSpeechMode(storageContext);
      const words: string[] = activeSpeechHotwords(await readSpeechHotwords(storageContext), this.courseTitles);


      if (!this.alive || token !== this.generation) return;
      this.mode = mode;
      const needsLocalModel: boolean = mode === 'system' && !await localSpeechModelStore.ready(storageContext);


      if (!this.alive || token !== this.generation) return;


      if (needsLocalModel) {
        this.cancelSpeech();
        this.needsLocalModel = true;
        this.notice = '首次使用本地识别需下载模型；也可在右上角设置选择云端识别';
        this.unregister = registerSpeechCancellation(() => this.cancelSpeech());
        return;
      }
      this.candidates = words;


      if (mode === 'cloud') await speechConfigStore.initialize(storageContext);
      const config: SpeechCloudConfig = mode === 'cloud' ? speechConfigStore.getEffectiveConfig() : speechConfigStore.getConfig();
      const key: string = mode === 'cloud' ? await speechConfigStore.resolveKey(config) : '';


      if (!this.alive || token !== this.generation) return;
      await this.session.start(mode, config, key, false, words);
    } catch (error) {


      if (this.alive && token === this.generation) {
        this.cancelSpeech();
        this.notice = (error as Error).message || '语音识别不可用，请重试';
      }
    }
  }

  private tapMicrophone(): void {


    if (this.phase === 'listening') this.session?.finish();
    else if (this.speechActive() && this.phase !== 'recognizing') this.cancelSpeech();
    else if (!this.speechActive()) this.startSpeech();
  }

  private appendTranscript(): void {
    try {
      this.inputText = appendSpeechDraft(this.inputText, this.pendingTranscript);
      this.revealSpeechDraftTail();
      this.pendingTranscript = '';
      this.notice = this.phase === 'error' ? '已将识别文字加入草稿，后续内容可能缺失，请核对后发送' : '已加入草稿';
    } catch (error) { this.notice = (error as Error).message; }
  }

  private revealSpeechDraftTail(): void {
    clearTimeout(this.draftTailTimer);
    const text: string = this.inputText;
    const conversation: string = this.conversationId;
    const generation: number = this.generation;
    const cursorRevision: number = this.draftCursorRevision;
    this.selectionStart = text.length; this.selectionEnd = text.length;

    this.draftTailTimer = setTimeout(() => {
      this.draftTailTimer = -1;


      if (!this.alive || !this.active || this.busy || this.readOnly || this.speechActive() ||
        this.inputText !== text || this.conversationId !== conversation || this.generation !== generation ||
        this.draftCursorRevision !== cursorRevision) return;
      this.controller.caretPosition(text.length);
    }, 50);
  }

  private useInterruptedTranscript(): void {


    if (this.phase !== 'error' || this.liveTranscript.trim().length === 0 ||
      this.pendingTranscript.length > 0 || this.busy || this.thinking || this.readOnly) return;

    this.pendingTranscript = this.liveTranscript;
    this.liveTranscript = '';
    this.appendTranscript();
  }

  private replaceWithHotword(word: string): void {
    try {
      const draft: string = replaceSpeechSelection(this.inputText, this.selectionStart, this.selectionEnd, word);


      if (draft.length > 300) { this.notice = '替换后超过 300 字，请先精简草稿'; return; }
      this.inputText = draft;
      this.selectionStart = 0; this.selectionEnd = 0; this.notice = '';
    } catch (error) { this.notice = (error as Error).message; }
  }

  private speechStatus(): string {


    if (this.phase === 'listening') {
      return (this.mode === 'cloud' ? '云端录音中' : '录音中') + ' · ' + this.seconds.toString() + ' / 30 秒';
    }
    return this.phase === 'recognizing' ? '正在识别…' :
      this.phase === 'starting' && this.mode === 'system' ? '正在加载语音模型…' : '正在准备录音…';
  }

  private canSwitchChatMode(): boolean {
    return !this.voiceActive && this.active && !this.busy && !this.thinking && !this.pickingAttachment &&
      !this.speechActive() && this.pendingTranscript.length === 0;
  }

  private chooseChatMode(mode: string): void {


    if (!this.canSwitchChatMode()) return;


    if (this.attachment !== undefined) { this.attachmentError = '请先发送或移除附件，再切换聊天模式。'; return; }
    this.closeModePicker();


    if (mode !== this.chatMode || this.readOnly) this.onChangeMode(mode);
  }

  @Builder
  private chatModeOption(mode: string, title: string, detail: string) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 8 }) {
        Column({ space: 3 }) {
          Text(title).fontSize(14).fontColor(StudyColors.forest)
          Text(detail).fontSize(11).lineHeight(17).fontColor(StudyColors.muted)
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)


        if (this.chatMode === mode) Text('✓').fontSize(16).fontColor(StudyColors.forest)
      }.width('100%').padding(10)
    }.id('chat-mode-' + mode).width('100%')
      .backgroundColor(this.chatMode === mode ? StudyColors.lime : Color.Transparent).borderRadius(12)
      .accessibilityText(title + (this.chatMode === mode ? '，当前模式' : ''))
      .enabled(this.canSwitchChatMode()).onClick(() => this.chooseChatMode(mode))
  }

  @Builder
  private microphone() {
    Button({ type: ButtonType.Normal }) {


      if (this.phase === 'listening') {
        Rect().width(13).height(13).radius(3).fill(Color.White)
      } else {
        Image($r('app.media.icon_mic')).width(20).height(20)
      }
    }.id('chat-speech-input').width(42).height(42)
    .backgroundColor(this.phase === 'listening' ? '#9D4E38' : StudyColors.surface)
    .border({ width: 1, color: this.phase === 'listening' ? '#9D4E38' : StudyColors.line }).borderRadius(15)
    .accessibilityText(this.phase === 'listening' ? '停止录音' : this.phase === 'recognizing' ? '正在识别' :
      this.speechActive() ? '取消启动录音' : '开始录音')
    .enabled(this.phase !== 'recognizing' && (this.speechActive() || this.canStart()))
    .onClick(() => this.tapMicrophone())
  }

  build() {
    Column({ space: 5 }) {
      if(this.voiceNotice) Text(this.voiceNotice).fontSize(12).fontColor(StudyColors.forest).padding({left:8,right:8})


      if (!this.speechActive() && !this.busy && !this.readOnly && this.inputText.trim().length > 0 &&
        this.pendingTranscript.length === 0 && this.candidates.length > 0) {
        Scroll() {
          Row({ space: 7 }) {
            ForEach(this.candidates, (word: string, index: number) => {
              Button(word, { type: ButtonType.Normal }).id('speech-hotword-candidate-' + index.toString())
                .height(34).borderRadius(11).fontSize(13).fontColor(StudyColors.forest)
                .backgroundColor(StudyColors.lime).enabled(this.selectionEnd !== this.selectionStart)
                .focusOnTouch(false).onClick(() => this.replaceWithHotword(word))
            }, (word: string): string => word)
          }
        }.width('100%').align(Alignment.Start).scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
      }


      if (this.attachment !== undefined) {
        Row({ space: 8 }) {
          ChatAttachmentBadge({ fileName: this.attachment.name }).layoutWeight(1)
          Button('移除', { type: ButtonType.Normal }).id('chat-attachment-remove').height(32)
            .fontSize(12).fontColor(StudyColors.forest).backgroundColor(Color.Transparent)
            .enabled(!this.busy && !this.pickingAttachment).onClick(() => this.attachment = undefined)
        }.width('100%').padding({ left: 10, right: 4 }).backgroundColor('#F1F3EB').borderRadius(12)
      }


      if (this.attachmentError.length > 0) {
        Text(this.attachmentError).fontSize(12).fontColor(StudyColors.orange).padding({ left: 8, right: 8 })
      }
      TextArea({ placeholder: this.voiceActive ? this.voiceStatus : this.chatMode === 'exam' ? '告诉我考试范围，输入题目或作答…' : this.chatMode === 'deep' ? '告诉我想学什么，或追问知识点…' : '发消息给学伴…', text: this.inputText, controller: this.controller })
        .id('chat-draft').width('100%').height(54).fontSize(15).fontColor(StudyColors.ink).placeholderColor('#657166')
        .padding(8).backgroundColor(Color.Transparent).maxLength(300).enterKeyType(EnterKeyType.Send)
        .onChange((text: string) => {


          if (text !== this.inputText && !this.speechActive()) {
            this.inputText = text;
            this.selectionStart = 0; this.selectionEnd = 0;


            if (this.pendingTranscript.length === 0) this.notice = '';
          }
        })
        .onTextSelectionChange((start: number, end: number) => {
          this.selectionStart = start; this.selectionEnd = end;
        })
        .onTouch((event: TouchEvent) => {


          if (event.type === TouchType.Down) { this.draftCursorRevision++; clearTimeout(this.draftTailTimer); }
        })
        .onSubmit(() => this.sendDraft())
        .enabled(!this.voiceActive && !this.busy && !this.readOnly && !this.speechActive())

      if (this.speechActive()) {
        Row({ space: 8 }) {
          Row() {}.width(7).height(7).borderRadius(3.5)
            .backgroundColor(this.phase === 'listening' ? '#9D4E38' : StudyColors.muted)
          Text(this.speechStatus()).id('chat-speech-status').fontSize(12).fontColor(StudyColors.forest).layoutWeight(1)
          Button('取消', { type: ButtonType.Normal }).id('chat-speech-cancel').height(36).borderRadius(11)
            .fontSize(12).fontColor(StudyColors.forest).backgroundColor(Color.Transparent).onClick(() => this.cancelSpeech())
        }.width('100%').padding({ left: 8 }).backgroundColor('#F1F3EB').borderRadius(12)
      } else if (this.notice.length > 0) {
        Text(this.notice).id('chat-speech-notice').width('100%').padding({ left: 8, right: 8 })
          .fontSize(12).fontColor(this.phase === 'done' && this.pendingTranscript.length === 0 ? StudyColors.forest : '#864530')
      }


      if (this.mode === 'system' && (this.phase === 'listening' || this.phase === 'recognizing' ||
        (this.phase === 'error' && this.liveTranscript.length > 0))) {
        SpeechTranscriptPreview({ text: this.liveTranscript, interrupted: this.phase === 'error' })


        if (this.phase === 'error') {
          Text('识别中断，后续内容可能缺失').id('chat-speech-interrupted-notice')
            .width('100%').fontSize(12).fontColor('#864530')
          Button('使用已识别文字', { type: ButtonType.Normal }).id('chat-speech-use-interrupted')
            .height(36).fontSize(12).borderRadius(11).fontColor(StudyColors.forest).backgroundColor(StudyColors.lime)
            .enabled(!this.busy && !this.thinking && !this.readOnly && this.pendingTranscript.length === 0)
            .onClick(() => this.useInterruptedTranscript())
        }
      }


      if (this.needsLocalModel && !this.speechActive()) {
        Column() {
          LocalSpeechModelCard({
            onReady: () => this.prepareLocalModel(),
            onDismiss: () => this.cancelSpeech()
          })
        }
          .width('100%').padding(12).backgroundColor('#F1F3EB').borderRadius(12)
      }


      if (this.pendingTranscript.length > 0) {
        TextArea({ text: this.pendingTranscript, placeholder: '精简识别结果' }).id('chat-speech-overflow')
          .width('100%').height(66).fontSize(14).maxLength(4000).backgroundColor('#F1F3EB').borderRadius(11)
          .onChange((text: string) => {
            this.pendingTranscript = text;


            if (text.length === 0) this.notice = '';
          })
        Row({ space: 8 }) {
          Button('放弃识别结果', { type: ButtonType.Normal }).height(36).fontSize(12)
            .fontColor(StudyColors.forest).backgroundColor(Color.Transparent)
            .onClick(() => { this.pendingTranscript = ''; this.notice = ''; })
          Button('追加到草稿', { type: ButtonType.Normal }).id('chat-speech-append').height(36).fontSize(12).borderRadius(11)
            .fontColor(StudyColors.forest).backgroundColor(StudyColors.lime).onClick(() => this.appendTranscript())
        }.width('100%').justifyContent(FlexAlign.End)
      }


      if (this.modePickerOpen) {
        Column({ space: 4 }) {
          this.chatModeOption('regular', '常规聊天', '自由问答、解题和文件交流')
          this.chatModeOption('exam', '考前复习', '先出题找薄弱点，再针对性讲解和补练')
          this.chatModeOption('deep', '深度学习', '详细讲解概念、原理和例子，逐步深入')


          if (this.attachment !== undefined) {
            Text('请先发送或移除附件，再切换模式。').fontSize(11).fontColor(StudyColors.orange).padding(8)
          }
        }.id('chat-mode-menu').width('100%').padding(6).backgroundColor('#F1F3EB').borderRadius(14)
      }
      Row({ space: 6 }) {
        IconButton({
          icon: $r('app.media.icon_plus'),
          label: '添加图片或文件',
          isEnabled: this.canStart() && !this.speechActive(),
          onAction: () => this.selectAttachment()
        }).id('chat-add-attachment')
        Button({ type: ButtonType.Normal }) {
          Row({ space: 4 }) {
            Text(this.chatMode === 'exam' ? '考前复习' : this.chatMode === 'deep' ? '深度学习' : '常规聊天').fontSize(12).maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(this.modePickerOpen ? '▴' : '▾').fontSize(12)
          }.padding({ left: 9, right: 9 })
        }.id('chat-mode-selector').padding(0).height(36).borderRadius(12)
          .fontColor(StudyColors.forest).backgroundColor(this.chatMode !== 'regular' ? StudyColors.lime : '#F1F3EB')
          .accessibilityText((this.chatMode === 'exam' ? '考前复习' : this.chatMode === 'deep' ? '深度学习' : '常规聊天') + '，点击切换模式')
          .enabled(this.canSwitchChatMode()).onClick(() => {
            this.controller.stopEditing(); this.modePickerOpen = !this.modePickerOpen;
          })


        if (this.modelName.length > 0) {
          Text(this.modelName).id('chat-model-name').fontSize(11).fontColor(StudyColors.muted)
            .layoutWeight(1).textAlign(TextAlign.End).maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .accessibilityText('当前会话模型，' + this.modelName)
        } else {
          Blank()
        }
        this.microphone()
        Button({ type: ButtonType.Normal }) {
          if(this.voiceActive || this.voiceEntry()) {
            Image(this.voiceActive?$r('app.media.icon_voice_chat_active'):$r('app.media.icon_voice_chat')).width(20).height(20)
          } else {
            Image($r('app.media.icon_send')).width(20).height(20)
          }
        }.id('chat-send').width(42).height(42).borderRadius(15)
        .backgroundColor(this.voiceActive?StudyColors.forest:StudyColors.lime)
        .accessibilityText(this.voiceActive?'退出语音聊天':this.voiceEntry()?'进入语音聊天':'发送消息')
        .enabled(this.voiceActive || (this.voiceEntry()?this.canStart():this.canSend()))
        .onClick(() => {if(this.voiceActive||this.voiceEntry())this.onToggleVoice();else this.sendDraft();})
      }.width('100%')
    }.id('chat-composer').width('100%').padding(8).backgroundColor(StudyColors.surface)
      .border({ width: 1, color: StudyColors.line }).borderRadius(19)
  }
}
