
import { DemoMessage } from '../models/StudyModels';
import { aiConfigService } from '../services/AIConfigService';
import { aiCredentialStore } from '../services/AICredentialStore';
import { AIConnectionService } from '../services/AIConnectionService';
import { createDemoMessages } from '../mock/PrototypeData';



export interface AISettingsActionsHost {
  cloudConfigured: boolean;
  activeModelName: string;
  chatStatus: string;
  chatReadOnly: boolean;
  initialized: boolean;
  showNotice(text: string): void;
  thinking: boolean;
  dataBusy: boolean;
  urlDraft: string;
  courseTools: boolean;
  keyDraft: string;
  modelChoices: string[];
  modelFilter: string;
  keyError: string;
  sheet: string;
  aiConnection: AIConnectionService;
  fetchingModels: boolean;
  testingConnection: boolean;
  connectionTestMessage: string;
  connectionTestSucceeded: boolean;
  savingKey: boolean;
  alive: boolean;
  newConversation(): Promise<void>;
}

export class AISettingsActions {
  static updateChatStatus(host: AISettingsActionsHost): void {
    const result = aiConfigService.getResult();
    host.cloudConfigured = result.status === 'configured';
    const profile = aiConfigService.getActiveProfile();
    host.activeModelName = profile === undefined ? '' : profile.model;
    if (profile !== undefined) {
      host.chatStatus = profile.protocol !== 'openai-chat-completions' ? '协议尚不支持 · 请检查模型配置' :
        aiCredentialStore.getKey(profile.credentialId) === undefined ? '请先设置模型密钥' : '';
    } else {
      host.chatStatus = result.status === 'unconfigured' ? '模拟对话' : result.message;
    }
    if (host.chatReadOnly) {
      host.chatStatus = '历史回看 · 模式或模型已变更 · 请新建对话继续';
    }
  }

  static welcomeMessages(host: AISettingsActionsHost): DemoMessage[] {
    if (!host.cloudConfigured) {
      return createDemoMessages();
    }
    return [{ id: 1, role: 'assistant', text: '你好，我是课间学伴。\n可以问我学术问题，或结合当前作业一起整理思路。\n\n开启学伴工具后，可以按你的提问查询本机课表和作业，并组合安排学习；导入课表仍需你确认。查询结果会发给当前模型用于回答，尚不能代你修改作业。点击麦克风可选择系统或云端语音输入，文字需确认发送。' }];
  }

  static openKeySheet(host: AISettingsActionsHost): void {
    if (!host.initialized) {
      host.showNotice('连接设置正在初始化，请稍后再试');
      return;
    }
    if (host.thinking || host.dataBusy) {
      host.showNotice('请等待当前回答完成，或先开始新对话');
      return;
    }
    const profile = aiConfigService.getActiveProfile();
    host.urlDraft = profile === undefined ? '' : profile.baseUrl;
    host.courseTools = profile === undefined ? false : profile.supportsToolCalling;
    host.keyDraft = profile === undefined ? '' : aiCredentialStore.getKey(profile.credentialId) || '';
    host.modelChoices = [];
    host.modelFilter = '';
    host.keyError = '';
    host.connectionTestMessage = '';
    host.sheet = 'ai-key';
  }

  static closeKeySheet(host: AISettingsActionsHost): void {
    host.aiConnection.cancel();
    host.fetchingModels = false;
    host.testingConnection = false;
    host.connectionTestMessage = '';
    host.keyDraft = '';
    host.urlDraft = '';
    host.modelChoices = [];
    host.modelFilter = '';
    host.keyError = '';
    host.sheet = 'settings';
  }

  static invalidateModelChoices(host: AISettingsActionsHost): void {
    host.aiConnection.cancel();
    host.fetchingModels = false;
    host.testingConnection = false;
    host.connectionTestMessage = '';
    host.modelChoices = [];
    host.modelFilter = '';
    host.keyError = '';
  }

  static async clearAIConnection(host: AISettingsActionsHost): Promise<void> {
    if (host.savingKey) {
      return;
    }
    host.savingKey = true;
    AISettingsActions.invalidateModelChoices(host);
    host.keyDraft = '';
    host.urlDraft = '';
    const result = await host.aiConnection.clear();
    host.savingKey = false;
    if (!host.alive) {
      return;
    }
    AISettingsActions.updateChatStatus(host);
    host.newConversation();
    host.keyError = result.status === 'success' ? '' : result.message;
    if (result.status === 'success') {
      host.showNotice('连接配置已清空');
    }
  }

  static async testConnection(host: AISettingsActionsHost): Promise<void> {
    if (host.savingKey || host.fetchingModels || host.testingConnection) return;
    host.connectionTestMessage = '';
    host.testingConnection = true;
    const result = await host.aiConnection.testConnection(host.urlDraft, host.keyDraft, host.activeModelName);
    if (!host.alive || host.sheet !== 'ai-key' || result.status === 'cancelled') return;
    host.testingConnection = false;
    host.connectionTestSucceeded = result.status === 'success';
    host.connectionTestMessage = result.message;
  }

  static async discoverModels(host: AISettingsActionsHost): Promise<void> {
    if (host.savingKey || host.fetchingModels || host.testingConnection) {
      return;
    }
    host.keyError = '';
    host.modelChoices = [];
    host.modelFilter = '';
    host.fetchingModels = true;
    const result = await host.aiConnection.discover(host.urlDraft, host.keyDraft);
    if (!host.alive || host.sheet !== 'ai-key' || result.status === 'cancelled') {
      return;
    }
    host.fetchingModels = false;
    host.modelChoices = result.models;
    host.keyError = result.status === 'error' ? result.message : '';
  }

  static async selectModel(host: AISettingsActionsHost, model: string): Promise<void> {
    if (host.savingKey || host.fetchingModels || host.testingConnection) {
      return;
    }
    host.savingKey = true;
    const result = await host.aiConnection.select(host.urlDraft, host.keyDraft, model, host.courseTools);
    host.savingKey = false;
    if (!host.alive) {
      return;
    }
    if (result.status !== 'success') {
      host.keyError = result.message;
      return;
    }
    AISettingsActions.closeKeySheet(host);
    AISettingsActions.updateChatStatus(host);
    host.newConversation();
    host.showNotice('已切换到 ' + model + '，可发送问题测试连接');
  }
}
