import { DemoMessage } from '../models/StudyModels';
import { StudyConversation, StudySession } from '../models/StudyPersistenceModels';
import { StudyRepository } from '../services/StudyRepository';
import { createRestoredContext } from '../services/StudyHistoryContext';
import { AIConversation } from '../services/AIConversation';



export interface ConversationActionsHost {
  tutoring?: boolean;
  chatMode?: string;
  thinking?: boolean;
  sessionId: string;
  sessionMode: string;
  sessionModelName: string;
  chatReadOnly: boolean;
  cloudConfigured: boolean;
  activeModelName: string;
  messages: DemoMessage[];
  messageId: number;
  hasOlder: boolean;
  taskStage: number;
  pendingTask: boolean;
  aiConversation: AIConversation;
  updateChatStatus(): void;
  scrollChat(): void;
  repository: StudyRepository | undefined;
  alive: boolean;
  sessions: StudySession[];
  showNotice(text: string): void;
  canWrite(): boolean;
  dataBusy: boolean;
  stopActiveTurn(): Promise<void>;
  welcomeMessages(): DemoMessage[];
  inputText: string;
  inputController: TextAreaController;
  sheet: string;
  switchTab(tab: number): void;
  chatScroller: Scroller;
  deletionId: string;
  deletionKind: string;
}

export class ConversationActions {
  static applyConversation(host: ConversationActionsHost, conversation: StudyConversation): void {
    host.tutoring = conversation.session.tutoring === true;
    host.chatMode = conversation.session.chatMode || (host.tutoring ? 'deep' : 'regular');
    host.sessionId = conversation.session.id;
    host.sessionMode = conversation.session.mode;
    host.sessionModelName = conversation.session.mode === 'cloud' ? conversation.session.model : '';
    host.chatReadOnly = conversation.session.mode !== (host.cloudConfigured ? 'cloud' : 'demo') ||
      (conversation.session.mode === 'cloud' && conversation.session.model !== host.activeModelName);

    host.messages = conversation.messages;
    host.messageId = host.messages.length === 0 ? 0 : host.messages[host.messages.length - 1].id;
    host.hasOlder = conversation.session.messageCount > host.messages.length;

    host.taskStage = conversation.session.taskStage;
    host.pendingTask = conversation.session.pendingTask;
    host.aiConversation.restore(host.sessionMode === 'cloud' ? createRestoredContext(host.messages) : []);
    host.updateChatStatus();
    host.scrollChat();
  }

  static async refreshSessions(host: ConversationActionsHost): Promise<void> {


    if (host.repository !== undefined) {
      try {
        const sessions: StudySession[] = await host.repository.listSessions();


        if (host.alive) {
          host.sessions = sessions;
        }
      } catch {
        host.showNotice('会话列表读取失败，请重新打开历史会话');
      }
    }
  }

  static async newConversation(host: ConversationActionsHost): Promise<void> {


    if (!host.canWrite() || host.repository === undefined) {
      return;
    }

    host.dataBusy = true;
    try {
      const mode: string = host.cloudConfigured ? 'cloud' : 'demo';
      if (!host.thinking && host.sessionId.length > 0 &&
        await host.repository.refreshNewSessionTime(host.sessionId, mode, host.activeModelName)) {
        await ConversationActions.refreshSessions(host);
        return;
      }
      await host.stopActiveTurn();
      const conversation: StudyConversation = await host.repository.createSession(
        mode, host.activeModelName, host.welcomeMessages());
      ConversationActions.applyConversation(host, conversation);
      host.inputText = '';
      await ConversationActions.refreshSessions(host);
      host.showNotice('已开始新对话，旧会话和作业保留');
    } catch {
      host.showNotice('新对话保存失败，请重试');
    } finally {
      host.dataBusy = false;
    }
  }

  static async startTutoring(host: ConversationActionsHost): Promise<void> {
    return ConversationActions.switchChatMode(host, 'deep');
  }


  static async newFocusedLearning(host: ConversationActionsHost, prompt: string, mode: string): Promise<boolean> {


    if (!['exam', 'deep'].includes(mode) || !prompt.trim() || !host.alive || !host.canWrite() || host.repository === undefined || host.thinking) return false;


    if (!host.cloudConfigured) { host.showNotice('请先配置学伴模型，再开始专项学习。'); return false; }
    host.dataBusy = true;
    try {
      await host.stopActiveTurn();
      const conversation: StudyConversation = await host.repository.createSession('cloud', host.activeModelName,
        [{ id: 1, role: 'assistant', createdAt: Date.now(), status: 'complete', text: '我们围绕这道错题进行专项学习，先梳理解题思路和相关知识点。' }], true, '', mode);


      if (!host.alive) return false;
      ConversationActions.applyConversation(host, conversation);
      host.inputText = prompt;
      host.switchTab(3);
      await ConversationActions.refreshSessions(host);
      return true;
    } catch {


      if (host.alive) host.showNotice('专项学习对话创建失败，原有对话保留，请重试。');
      return false;
    } finally { host.dataBusy = false; }
  }

  static async switchChatMode(host: ConversationActionsHost, target: string | boolean): Promise<void> {
    const chatMode: string = typeof target === 'boolean' ? (target ? 'deep' : 'regular') : target;


    if (!['regular', 'exam', 'deep'].includes(chatMode)) return;
    const tutoring: boolean = chatMode !== 'regular';
    const current: string = host.chatMode || (host.tutoring ? 'deep' : 'regular');


    if (current === chatMode && !host.chatReadOnly) return;


    if (!host.canWrite() || host.repository === undefined || host.thinking) return;


    if (tutoring && !host.cloudConfigured) { host.showNotice('请先在 AI 连接设置配置模型与密钥，再使用考前复习或深度学习。'); return; }

    const draft: string = host.inputText;
    host.dataBusy = true;
    try {
      await host.stopActiveTurn();
      const mode: string = host.cloudConfigured ? 'cloud' : 'demo';
      const partnerId: string = await host.repository.readChatModePartner(host.sessionId, chatMode);
      const sessions: StudySession[] = await host.repository.listSessions();


      if (!host.alive) return;
      const previous: StudySession | undefined = sessions.find((session: StudySession): boolean =>
        session.id === partnerId && (session.chatMode || (session.tutoring ? 'deep' : 'regular')) === chatMode && session.mode === mode &&
        (mode !== 'cloud' || session.model === host.activeModelName));
      let conversation: StudyConversation;


      if (previous !== undefined) {
        conversation = await host.repository.openSession(previous.id);
      } else {
        const welcome: DemoMessage[] = tutoring ? [{ id: 1, role: 'assistant', createdAt: Date.now(), status: 'complete',
          text: chatMode === 'exam' ? '你准备复习哪门课、哪些章节或题型？也可以直接输入一道题。\n\n范围明确后，我会先出1—2道诊断题，每题提供A—D选项，你可以直接回复字母；答错后会针对知识点讲解和补练，不会可以直接说“不会”，也可以随时跳过或结束。' :
            '你想学习或巩固什么内容？之前学到哪里了？\n\n告诉我目标和基础，我会按知识点详细讲清概念、原理、推导和例子，说明常见误区，再用少量问题检查理解。我们分段推进，你随时可以追问、跳过或结束，之后切回深度学习还能继续。' }] : host.welcomeMessages();

        const canPair: boolean = host.sessionMode === mode &&
          (mode !== 'cloud' || host.sessionModelName === host.activeModelName);
        conversation = await host.repository.createSession(mode, host.activeModelName, welcome, tutoring,
          canPair ? host.sessionId : '', chatMode);
      }


      if (!host.alive) return;
      ConversationActions.applyConversation(host, conversation);
      host.inputText = draft;
      host.switchTab(3);
      await ConversationActions.refreshSessions(host);
    } catch {


      if (host.alive) {
        host.aiConversation.restore(host.sessionMode === 'cloud' ? createRestoredContext(host.messages) : []);
        host.showNotice('模式切换失败，原有对话和草稿保留，请重试。');
      }
    }
    finally { host.dataBusy = false; }
  }

  static async openHistory(host: ConversationActionsHost): Promise<void> {


    if (!host.canWrite()) {
      return;
    }
    host.inputController.stopEditing();
    await ConversationActions.refreshSessions(host);
    host.sheet = 'history';
  }

  static async openConversation(host: ConversationActionsHost, id: string): Promise<void> {


    if (!host.canWrite() || host.repository === undefined) {
      return;
    }
    host.dataBusy = true;
    try {
      await host.stopActiveTurn();
      ConversationActions.applyConversation(host, await host.repository.openSession(id));
      host.inputText = '';
      host.sheet = '';
      host.switchTab(3);
    } catch {
      host.showNotice('历史读取失败，未删除记录，请重试');
    } finally {
      host.dataBusy = false;
    }
  }

  static async loadOlderMessages(host: ConversationActionsHost): Promise<void> {


    if (!host.canWrite() || host.repository === undefined || host.messages.length === 0) {
      return;
    }
    host.dataBusy = true;
    try {
      const older: DemoMessage[] = await host.repository.loadOlderMessages(host.sessionId, host.messages[0].id);
      host.messages = older.concat(host.messages);
      const session: StudySession | undefined = host.sessions.find((item: StudySession) => item.id === host.sessionId);
      host.hasOlder = session !== undefined && session.messageCount > host.messages.length;
      host.chatScroller.scrollEdge(Edge.Top);
    } catch {
      host.showNotice('更早消息读取失败，请重试');
    } finally {
      host.dataBusy = false;
    }
  }

  static requestDeleteSession(host: ConversationActionsHost, id: string): void {
    host.deletionId = id;
    host.deletionKind = 'session';
  }

  static async deleteConversation(host: ConversationActionsHost, id: string): Promise<void> {


    if (!host.canWrite() || host.repository === undefined) {
      return;
    }
    host.dataBusy = true;
    try {


      if (id === host.sessionId) {
        await host.stopActiveTurn();
      }
      await host.repository.deleteSession(id);
      await ConversationActions.refreshSessions(host);


      if (id === host.sessionId) {
        const conversation: StudyConversation = host.sessions.length > 0 ?
          await host.repository.openSession(host.sessions[0].id) :
          await host.repository.createSession(host.cloudConfigured ? 'cloud' : 'demo', host.activeModelName, host.welcomeMessages());
        ConversationActions.applyConversation(host, conversation);
        await ConversationActions.refreshSessions(host);
      }
      host.showNotice('会话已从本机删除');
    } catch {
      host.showNotice('会话删除失败，请重试');
    } finally {
      host.dataBusy = false;
    }
  }
}
