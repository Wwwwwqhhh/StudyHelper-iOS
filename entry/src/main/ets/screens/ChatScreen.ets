
import display from '@ohos.display';
import { StudyColors } from '../theme/StudyTheme';
import { DemoMessage } from '../models/StudyModels';
import { IconButton } from '../components/IconButton';
import { MessageBubble } from '../components/MessageBubble';
import { StudyBadge } from '../components/StudyBadge';
import { ChatComposer } from '../components/ChatComposer';
import { SpeechInputMeter, SpeechMeterHistory } from '../components/SpeechInputMeter';
import { cancelActiveSpeech, registerVoiceChatLifecycle, voiceAppIsForeground, setNativeVoiceForeground } from '../services/SpeechLifecycle';
import { VoiceChatController, VoiceChatView } from '../services/VoiceChatController';
import { getAIStorageContext } from '../services/AIStartupService';
import { currentPlatform } from '../services/CurrentPlatform';
import { ChatAttachment } from '../services/ChatAttachment';
import { KnowledgeCitation } from '../services/KnowledgeCitations';

@Component
export struct ChatScreen {
  @Prop @Watch('voicePageChanged') active: boolean = true;
  @Prop chatMode: string = 'regular';
  onChangeMode: (mode: string) => void = () => {};
  @Link @Watch('voiceUpdated') messages: DemoMessage[];
  @Link inputText: string;
  @Prop @Watch('voiceUpdated') thinking: boolean = false;
  @Prop @Watch('voiceUpdated') pendingTask: boolean = false;
  @Prop @Watch('voiceUpdated') busy: boolean = false;
  @Prop hasOlder: boolean = false;
  @Prop @Watch('voiceUpdated') readOnly: boolean = false;
  @Prop @Watch('voiceConversationChanged') conversationId: string = '';
  @Prop statusText: string = '';
  @Prop modelName: string = '';
  @Prop courseTitles: string[] = [];
  @State private longReplyThreshold: number = 0;
  @State private replyViewportHeight: number = 0;
  chatScroller: Scroller = new Scroller();
  inputController: TextAreaController = new TextAreaController();
  onSendMessage: (text: string, attachment?: ChatAttachment, onAccepted?: () => void) => void = () => {};
  onNewConversation: () => void = () => {};
  onConfirmTask: () => void = () => {};
  onCancelTask: () => void = () => {};
  onOpenHistory: () => void = () => {};
  onLoadOlder: () => void = () => {};
  onImportAction: (id: string, open: boolean) => void = (id: string, open: boolean) => {};
  onKnowledgeCitation: (citation: KnowledgeCitation) => void = () => {};
  isVoicePageVisible: () => boolean = () => true;
  onVoiceSend: (text: string, accepted: (id: number) => void) => Promise<void> = async () => {};
  @State private voiceView: VoiceChatView = {active:false,status:'',preview:'',previewLabel:''};
  private meter: SpeechMeterHistory = new SpeechMeterHistory();
  private voice: VoiceChatController | undefined = undefined;
  private voiceOwner: string = '';
  private voiceAlive: boolean = false;
  private voiceRevision: number = 0;
  @State private voiceNotice: string = '';
  private voiceNoticeTimer: number = -1;
  private voiceScrollTimer: number = -1;
  private unregisterVoice: (() => void) | undefined = undefined;
  private unregisterNativeVoice: (() => void) | undefined = undefined;
  aboutToAppear(): void {
    this.voiceAlive=true;
    const revision:number=++this.voiceRevision;
    this.voice=new VoiceChatController((view:VoiceChatView)=>{
      if(!this.voiceAlive||revision!==this.voiceRevision||this.voiceOwner!==this.conversationId)return;
      const changed:boolean=this.voiceView.preview!==view.preview||this.voiceView.previewLabel!==view.previewLabel;
      if (!changed && this.voiceView.active === view.active && this.voiceView.status === view.status) return;
      this.voiceView=view;
      if (view.active && changed && view.preview.length > 0) {
        this.followVoiceTail();
      }
    },(text:string,accepted:(id:number)=>void)=>{
      if(!this.voiceVisible()||this.voiceOwner!==this.conversationId)return Promise.resolve();
      return this.onVoiceSend(text,accepted);
    }, (level: number) => {
      if (revision === this.voiceRevision && this.voiceOwner === this.conversationId) this.updateInputLevel(level);
    });
    this.unregisterVoice=registerVoiceChatLifecycle(()=>this.voice?.suspend(),()=>this.syncVoiceVisibility(),()=>this.stopVoice(),()=>this.voice?.ownsModel()===true);
    this.syncVoiceVisibility();
    if(currentPlatform()==='android'){
      import('../services/AndroidVoiceChat').then(async adapter=>{
        if(!this.voiceAlive||revision!==this.voiceRevision)return;
        const unregister=await adapter.registerVoiceVisibility((visible:boolean)=>{
          if(this.voiceAlive&&revision===this.voiceRevision)setNativeVoiceForeground(visible);
        });
        if(!this.voiceAlive||revision!==this.voiceRevision)unregister();else this.unregisterNativeVoice=unregister;
      }).catch(()=>console.warn('VoiceChat native lifecycle unavailable'));
    }
  }
  aboutToDisappear():void {
    this.voiceAlive=false;this.voiceRevision++;
    clearTimeout(this.voiceScrollTimer);
    this.voiceScrollTimer = -1;
    this.meter.push(-1);
    this.voice?.stop();this.voice=undefined;this.voiceOwner='';
    this.unregisterVoice?.();this.unregisterVoice=undefined;
    this.unregisterNativeVoice?.();this.unregisterNativeVoice=undefined;
    clearTimeout(this.voiceNoticeTimer);this.voiceNotice='';
  }
  private voiceVisible():boolean {return this.voiceAlive&&this.active&&this.isVoicePageVisible()&&!this.readOnly&&voiceAppIsForeground();}
  private followVoiceTail(): void {
    if (!this.voiceView.active || this.voiceScrollTimer !== -1) return;
    const owner: string = this.voiceOwner;
    this.voiceScrollTimer = setTimeout(() => {
      this.voiceScrollTimer = -1;
      if (this.voiceVisible() && this.voiceView.active && owner === this.voiceOwner &&
        owner === this.conversationId) {
        this.chatScroller.scrollEdge(Edge.Bottom);
      }
    }, 32);
  }

  private updateInputLevel(level: number): void {
    if (level < 0 || !this.voiceVisible()) {
      this.meter.push(-1);
      return;
    }
    this.meter.push(level);
  }
  private voicePageChanged():void {this.syncVoiceVisibility();}
  private voiceConversationChanged():void {this.syncVoiceVisibility();}
  private stopVoice():void {
    this.voice?.stop();this.voiceOwner='';
    this.meter.push(-1);
    this.voiceView={active:false,status:'',preview:'',previewLabel:''};
    clearTimeout(this.voiceNoticeTimer);this.voiceNotice='';
  }
  private voiceUpdated():void {this.syncVoiceVisibility();}
  private syncVoiceVisibility():void {
    if(this.voice===undefined)return;
    if(this.voiceOwner!==this.conversationId){
      this.voice.suspend();
      this.meter.push(-1);
      this.voiceView={active:false,status:'',preview:'',previewLabel:''};
      clearTimeout(this.voiceNoticeTimer);this.voiceNotice='';return;
    }
    const visible:boolean=this.voiceVisible();
    const pendingImport:boolean=this.messages.some((message:DemoMessage):boolean=>message.importActionState==='pending'||message.importActionState==='browsing');
    if(!visible){
      this.voice.suspend();this.voice.update(false,this.messages);
      clearTimeout(this.voiceNoticeTimer);this.voiceNotice='';return;
    }
    // Refresh the current conversation and permissions before opening audio again.
    const confirmation:boolean=this.pendingTask||pendingImport;
    this.voice.update(!this.busy&&!this.thinking&&!confirmation,this.messages,confirmation?'请先处理待确认操作':'');
    this.voice.resume();
  }
  private showVoiceNotice(text:string):void {
    clearTimeout(this.voiceNoticeTimer);this.voiceNotice=text;
    this.voiceNoticeTimer=setTimeout(()=>{if(this.voiceAlive)this.voiceNotice='';},1700);
  }
  private toggleVoice():void {
    if(this.voice?.active()&&this.voiceOwner===this.conversationId){this.stopVoice();this.showVoiceNotice('已退出语音聊天');return;}
    if(!this.voiceVisible()||this.busy||this.thinking||this.conversationId==='')return;
    const context=this.getUIContext().getHostContext();if(context===undefined)return;
    this.inputController.stopEditing();cancelActiveSpeech();
    if(this.voice?.active())this.stopVoice();
    this.voiceOwner=this.conversationId;this.syncVoiceVisibility();
    this.showVoiceNotice('已进入语音聊天');
    this.voice?.start(getAIStorageContext(context),this.courseTitles);
  }
  @BuilderParam homeworkContent: () => void = this.emptyHomework;

  @Builder
  emptyHomework() {}

  private updateReplyViewport(height: number): void {
    if (height <= 0) return;
    let screenHeight: number = height;
    try {
      screenHeight = this.getUIContext().px2vp(display.getDefaultDisplaySync().height) || height;
    } catch {
      // Keep the chat usable if the platform cannot report a display size.
    }
    this.longReplyThreshold = screenHeight * 0.75;
    this.replyViewportHeight = Math.min(this.longReplyThreshold, Math.max(96, height - 48));
  }

  @Builder
  confirmationCard() {
    Column({ space: 12 }) {
      Row() {
        StudyBadge({ label: '等待确认 · 模拟工具', fillColor: StudyColors.lime })
        Blank()
        Image($r('app.media.icon_tasks'))
          .width(20)
          .height(20)
      }
      Text('数据库实验报告')
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .fontColor(StudyColors.ink)
      Text('数据库原理\n截止：10月23日 · 周五 18:00')
        .fontSize(12)
        .lineHeight(21)
        .fontColor(StudyColors.muted)
      Row({ space: 10 }) {
        Button('取消', { type: ButtonType.Normal })
          .fontSize(13)
          .height(40)
          .layoutWeight(1)
          .backgroundColor('#E8EBDF')
          .fontColor(StudyColors.ink)
          .borderRadius(12)
          .onClick(() => this.onCancelTask())
        Button('确认添加', { type: ButtonType.Normal })
          .fontSize(13)
          .height(40)
          .layoutWeight(1)
          .backgroundColor(StudyColors.forest)
          .fontColor('#FFFDF8')
          .borderRadius(12)
          .onClick(() => this.onConfirmTask())
      }
      .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(19)
    .backgroundColor('#F0F3E2')
    .border({ width: 1, color: '#D7DEBE' })
    .borderRadius(19)
    .margin({ bottom: 18 })
  }

  @Builder
  promptChip(label: string) {
    Button(label, { type: ButtonType.Normal })
      .fontSize(12)
      .fontColor(StudyColors.forest)
      .backgroundColor(StudyColors.surface)
      .border({ width: 1, color: StudyColors.line }).borderRadius(12)
      .height(34)
      .padding({ left: 12, right: 12 })
      .onClick(() => { cancelActiveSpeech(); this.onSendMessage(label); })
      .enabled(!this.voiceView.active && !this.thinking && !this.busy && !this.readOnly)
  }

  build() {
    Column() {
      Row({ space: 6 }) {
        Button('历史会话', { type: ButtonType.Normal })
          .fontSize(13).height(36).fontColor(StudyColors.forest)
          .backgroundColor(StudyColors.surface).border({ width: 1, color: StudyColors.line }).borderRadius(12)
          .enabled(!this.busy).onClick(() => { cancelActiveSpeech(); this.onOpenHistory(); })
        IconButton({
          icon: $r('app.media.icon_plus'),
          label: '开始新对话',
          isEnabled: !this.busy,
          onAction: () => {
            cancelActiveSpeech();
            this.inputController.stopEditing();
            this.stopVoice();
            this.onNewConversation();
          }
        })
        .id('new-conversation')
        if (this.statusText.length > 0) {
          Text(this.statusText).fontSize(11).lineHeight(15).fontColor(StudyColors.muted)
            .textAlign(TextAlign.End).layoutWeight(1).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .width('100%')
      .constraintSize({ maxWidth: 720 })
      .padding({ left: 18, right: 18, bottom: 7 })
      Divider().color(StudyColors.line)
      Stack() {
        Scroll(this.chatScroller) {
          Column() {
            if (this.hasOlder) {
              Button('加载更早的消息', { type: ButtonType.Normal })
                .fontSize(12)
                .fontColor(StudyColors.forest)
                .backgroundColor(StudyColors.surface).border({ width: 1, color: StudyColors.line }).borderRadius(12)
                .margin({ bottom: 12 })
                .enabled(!this.busy)
                .onClick(this.onLoadOlder)
            }
            ForEach(this.messages, (message: DemoMessage) => {
              MessageBubble({ message: message, busy: this.busy || this.readOnly,
                onKnowledgeCitation: (citation: KnowledgeCitation) => this.onKnowledgeCitation(citation),
                longReplyThreshold: this.longReplyThreshold, replyViewportHeight: this.replyViewportHeight,
                onImportAction: (id: string, open: boolean) => {
                  if (open) cancelActiveSpeech();
                  this.onImportAction(id, open);
                } })
            }, (message: DemoMessage) => this.conversationId + '-' + message.id.toString() + '-' + message.status + '-' + message.importActionState)
            if (this.thinking) {
              Text('学伴正在整理思路 · · ·')
                .fontSize(12)
                .fontColor('#56675E')
                .margin({ bottom: 14 })
            }
            if (this.pendingTask && !this.readOnly) {
              this.confirmationCard()
            }
            this.homeworkContent()
            if(this.voiceView.active&&this.voiceView.preview){
              Row(){Blank()
                Column({space:4}){
                  if (this.voiceView.previewLabel) {
                    Text(this.voiceView.previewLabel).fontSize(11).fontColor(StudyColors.muted)
                  }
                  Row({ space: 8 }) {
                    if (this.voiceView.preview === '正在聆听…' || this.voiceView.previewLabel === '正在聆听') {
                      Row() {}.width(9).height(9).borderRadius(5).backgroundColor(StudyColors.forest)
                    }
                    Text(this.voiceView.preview).fontSize(14).fontColor(StudyColors.forest).lineHeight(22)
                      .fontWeight(this.voiceView.previewLabel ? FontWeight.Normal : FontWeight.Medium)
                  }
                }.alignItems(HorizontalAlign.Start).padding(12).constraintSize({maxWidth:'92%'})
                  .border({width:1,color:'#B6C5A6',style:BorderStyle.Dashed}).borderRadius(16).backgroundColor('#EDF1E3')
              }.width('100%').margin({bottom:12})
            }
          }
          .width('100%')
          .constraintSize({ maxWidth: 720 })
          .alignItems(HorizontalAlign.Start)
          .padding({ left: 18, right: 18, top: 18, bottom: 8 })
          .onAreaChange((previous: Area, area: Area) => {
            if (previous.height !== area.height && this.voiceView.preview) this.followVoiceTail();
          })
        }
        .width('100%').height('100%')
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
        .onAreaChange((previous: Area, area: Area) => {
          this.updateReplyViewport(Number(area.height));
          if (previous.height !== area.height && this.voiceView.preview) {
            this.followVoiceTail();
          }
        })
        SpeechInputMeter({ history: this.meter })
      }.layoutWeight(1).width('100%')
      Column({ space: 8 }) {
        Row() {
          if (this.chatMode !== 'regular') {
            Text(this.chatMode === 'exam' ? '考前复习' : '深度学习').fontSize(12).fontColor(StudyColors.forest)
            Button(this.chatMode === 'exam' ? '继续练习' : '继续学习').id('tutor-continue')
              .onClick(() => this.onSendMessage(this.chatMode === 'exam' ? '继续复习，请根据我的薄弱点出题' : '继续学习'))
              .fontSize(12).height(32).fontColor(StudyColors.forest).backgroundColor(StudyColors.surface)
              .enabled(!this.voiceView.active && !this.busy && !this.thinking && !this.readOnly)
            Button('跳过').id('tutor-skip').onClick(() => this.onSendMessage('跳过当前知识点'))
              .fontSize(12).height(32).fontColor(StudyColors.forest).backgroundColor(StudyColors.surface)
              .enabled(!this.voiceView.active && !this.busy && !this.thinking && !this.readOnly)
            Button('结束').id('tutor-end').onClick(() => this.onSendMessage('结束本次学习，请简要总结知识点和待巩固内容'))
              .fontSize(12).height(32).fontColor(StudyColors.forest).backgroundColor(StudyColors.surface)
              .enabled(!this.voiceView.active && !this.busy && !this.thinking && !this.readOnly)
          } else {
            this.promptChip('你可以做什么')
          }
        }.width('100%')
        ChatComposer({ voiceActive:this.voiceView.active, voiceStatus:this.voiceView.status === '正在聆听…' ? '' : this.voiceView.status, voiceNotice:this.voiceNotice, onToggleVoice:()=>this.toggleVoice(), inputText: this.$inputText, active: this.active, controller: this.inputController, courseTitles: this.courseTitles,
          onSpeechInputLevel: (level: number) => { if (!this.voiceView.active) this.updateInputLevel(level); },
          chatMode: this.chatMode, onChangeMode: this.onChangeMode,
          busy: this.busy, thinking: this.thinking, readOnly: this.readOnly, conversationId: this.conversationId,
          modelName: this.modelName, onSend: (text: string, attachment?: ChatAttachment, onAccepted?: () => void) =>
            this.onSendMessage(text, attachment, onAccepted) })
      }.width('100%').constraintSize({ maxWidth: 720 }).padding({ left: 18, right: 18, top: 6, bottom: 9 })
    }
    .width('100%')
    .height('100%')
  }
}
