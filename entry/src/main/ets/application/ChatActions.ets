import { DemoMessage, DemoTask, DemoChatReply } from '../models/StudyModels';
import { createAIStudyContextText } from '../services/AIStudyContextService';
import { AIChatResult } from '../models/AIChatModels';
import { aiConfigService } from '../services/AIConfigService';
import { aiCredentialStore } from '../services/AICredentialStore';
import { StudyConversation } from '../models/StudyPersistenceModels';
import { StudyRepository } from '../services/StudyRepository';
import { AIConversation } from '../services/AIConversation';
import { generateDemoReply } from '../services/DemoChatService';
import { limitVoiceReply } from '../services/VoiceReply';
import { PendingStudyReply } from '../models/StudyAppModels';
import { needsCourseImportGuidance } from '../services/CourseImportGuidance';
import { ChatAttachment, chatAttachmentMessage, imageInputRejection, isOfficeAttachment, supportsOfficeAttachments } from '../services/ChatAttachment';



export interface ChatActionsHost {
  tutoring?: boolean;
  chatMode?: string;
  canWrite(): boolean;
  repository: StudyRepository | undefined;
  chatReadOnly: boolean;
  thinking: boolean;
  showNotice(text: string): void;
  initialized: boolean;
  openKeySheet(): void;
  sessionId: string;
  messageId: number;
  dataBusy: boolean;
  switchTab(tab: number): void;
  inputText: string;
  messages: DemoMessage[];
  scrollChat(): void;
  turnGeneration: number;
  refreshSessions(): Promise<void>;
  alive: boolean;
  aiConversation: AIConversation;
  tasks: DemoTask[];
  replyTimer: number;
  taskStage: number;
  pendingTask: boolean;
  remainingTasks(): number;
  savingReply: boolean;
  pendingReply: PendingStudyReply | undefined;
  storageReady: boolean;
  storageError: string;
  applyConversation(conversation: StudyConversation): void;
  beginHomeworkFromAgent?(sessionId: string,userId: number,generation: number,text: string,voiceOrigin?: boolean): Promise<void>;
}

export class ChatActions {
  static async sendMessage(host: ChatActionsHost, text: string, attachment?: ChatAttachment,
    onAccepted?: () => void, onVoiceAccepted?: (id: number) => void): Promise<void> {
    const content: string = attachment === undefined ? text.trim() : chatAttachmentMessage(text, attachment);


    if (!host.canWrite() || host.repository === undefined || host.chatReadOnly) {
      return;
    }


    if (host.thinking) {
      host.showNotice('学伴正在整理这条消息');
      return;
    }


    if (content.length === 0) {
      host.showNotice('写点什么，再发送吧');
      return;
    }


    if (!host.initialized) {
      host.showNotice('模型配置正在读取，请稍后再发送');
      return;
    }
    const result = aiConfigService.getResult();


    if (result.status === 'configured' && result.config !== undefined) {
      const profile = aiConfigService.getActiveProfile();


      if (profile?.protocol !== 'openai-chat-completions') {
        host.showNotice('此版本只支持 OpenAI Chat Completions，请修改 protocol');
        return;
      }


      if (attachment !== undefined && isOfficeAttachment(attachment) && !supportsOfficeAttachments(profile.baseUrl)) {
        host.showNotice('Word 和 PowerPoint 需要有文档接口权限的千问连接。当前连接可改发 PDF。');
        return;
      }


      if (attachment?.mime?.startsWith('image/')) {
        const rejection: string = imageInputRejection(profile);


        if (rejection.length > 0) {
          host.showNotice(rejection);
          return;
        }
      }


      if (aiCredentialStore.getKey(profile.credentialId) === undefined) {


        if (attachment === undefined && needsCourseImportGuidance(content)) host.showNotice('本次未发起导入。请先设置当前模型的 API Key，并在“AI 工具权限”开启相应工具。');
        host.openKeySheet();
        return;
      }
    } else if (result.status !== 'unconfigured') {
      host.showNotice(result.message);
      return;
    }


    if (result.status === 'unconfigured' && attachment !== undefined) {
      host.showNotice('请先配置 AI 连接，再发送附件');
      host.openKeySheet();
      return;
    }


    if (result.status === 'unconfigured' && needsCourseImportGuidance(content)) {
      host.showNotice('本次未发起导入。请先在 AI 连接设置配置模型与密钥，并在“AI 工具权限”开启相应工具；也可选择手动导入。');
      host.openKeySheet();
      return;
    }
    const sessionId: string = host.sessionId;
    const user: DemoMessage = {
      id: host.messageId + 1,
      role: 'user',
      text: content,
      createdAt: Date.now(),
      status: 'pending'
    };
    host.dataBusy = true;
    try {

      await host.repository.appendUserMessage(sessionId, user);
    } catch {
      host.showNotice('消息保存失败，尚未发送，请重试');
      host.dataBusy = false;
      return;
    }
    host.dataBusy = false;
    // A voice turn may finish saving after the user has already left the chat page.
    if(onVoiceAccepted===undefined)host.switchTab(3);
    host.inputText = '';
    onAccepted?.();
    host.messageId = user.id;
    host.messages = host.messages.concat([user]);
    host.thinking = true;
    host.scrollChat();
    host.turnGeneration += 1;
    onVoiceAccepted?.(user.id);

    const generation: number = host.turnGeneration;
    await host.refreshSessions();


    if (!host.alive || generation !== host.turnGeneration || sessionId !== host.sessionId) {
      return;
    }


    if (result.status === 'configured' && result.config !== undefined) {
      host.aiConversation.send(result.config, content, createAIStudyContextText([], host.tasks), sessionId,
        attachment !== undefined, attachment, host.tutoring === true, host.chatMode || 'deep', onVoiceAccepted !== undefined)
        .then((answer: AIChatResult) => {


          if (answer.status === 'tools' && answer.toolCalls !== undefined) {
            const call = answer.toolCalls[0];


            if (call.function.name === 'open_homework_sync' && call.function.arguments.replace(/\s/g,'')==='{}' && host.beginHomeworkFromAgent) {
              host.beginHomeworkFromAgent(sessionId,user.id,generation,content,onVoiceAccepted!==undefined).catch(() => {
                ChatActions.finishReply(host,sessionId,user.id,generation,'作业 Agent 未能启动，请重试。',false,0,false);
              });
            } else if (call.function.name === 'open_course_import' && call.function.arguments.replace(/\s/g, '') === '{}') {
              ChatActions.finishReply(host, sessionId, user.id, generation,
                '可以，请确认下方卡片，再自行登录教务网页并进入课表。', true, 0, false, call.id);
            } else {
              ChatActions.finishReply(host, sessionId, user.id, generation, '导入工具参数无效，未执行操作，请重新表达导入意愿。', false, 0, false);
            }
          } else if (answer.status !== 'cancelled') {
            ChatActions.finishReply(host, sessionId, user.id, generation, answer.text, answer.status === 'success', 0, false, '', answer.tutoringStateJson, answer.learningMistakesJson);
          }
        });
    } else {
      host.replyTimer = setTimeout(() => {


        if (!host.alive || generation !== host.turnGeneration) {
          return;
        }
        const answer: DemoChatReply = generateDemoReply(content, host.taskStage, host.pendingTask, host.remainingTasks());
        const replyText: string = onVoiceAccepted ? limitVoiceReply(answer.text) : answer.text;
        ChatActions.finishReply(host, sessionId, user.id, generation, replyText, true, answer.taskStage, answer.pendingTask);
      }, 650);
    }
  }

  static finishReply(host: ChatActionsHost, sessionId: string, userId: number, generation: number, text: string,
    success: boolean, stage: number, pending: boolean, importCallId: string = '', tutoringStateJson?: string, learningMistakesJson?: string): void {
    const reply: PendingStudyReply = {
      tutoringStateJson: tutoringStateJson,
      learningMistakesJson: learningMistakesJson,
      sessionId: sessionId,
      userId: userId,
      generation: generation,
      reply: { id: userId + 1, role: success ? 'assistant' : 'error', text: text, createdAt: Date.now(),
        importActionId: importCallId.length > 0 ? sessionId + '-' + userId.toString() + '-' + importCallId : undefined,
        importCallId: importCallId.length > 0 ? importCallId : undefined },
      success: success,
      stage: stage,
      pending: pending
    };
    ChatActions.saveReply(host, reply);
  }

  static async saveReply(host: ChatActionsHost, value: PendingStudyReply): Promise<void> {


    if (!host.alive || value.generation !== host.turnGeneration || host.repository === undefined || host.savingReply) {
      return;
    }
    host.savingReply = true;
    host.dataBusy = true;
    let committed: boolean = false;
    try {
      await host.repository.completeTurn(value.sessionId, value.userId, value.reply, value.success, value.stage, value.pending, value.tutoringStateJson, value.learningMistakesJson);
      committed = true;


      if (!host.alive || value.generation !== host.turnGeneration) {
        return;
      }
      host.pendingReply = undefined;
      host.storageReady = true;
      host.storageError = '';
      const conversation: StudyConversation = await host.repository.openSession(value.sessionId);
      host.applyConversation(conversation);
      await host.refreshSessions();
    } catch {
      host.pendingReply = committed ? undefined : value;
      host.storageReady = false;
      host.storageError = committed ? '回答已保存，但读取失败。请重试读取。' :
        '回答未能保存。点击重试保存只重试写入，不会重复请求模型。';
    } finally {


      if (value.generation === host.turnGeneration) {
        host.thinking = false;
      }
      host.savingReply = false;
      host.dataBusy = false;
    }
  }

  static async stopActiveTurn(host: ChatActionsHost): Promise<void> {
    host.turnGeneration += 1;
    host.aiConversation.reset();
    clearTimeout(host.replyTimer);
    host.thinking = false;


    if (host.repository !== undefined && host.sessionId.length > 0) {
      await host.repository.interruptTurn(host.sessionId);
    }
  }
}
