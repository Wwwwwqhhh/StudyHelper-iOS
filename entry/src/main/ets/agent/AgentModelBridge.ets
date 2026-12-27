
import { AIConfiguration } from '../models/AIConfigModels';
import { AIChatMessage, AIToolDefinition } from '../models/AIChatModels';
import { OpenAIChatService } from '../services/OpenAIChatService';
import { copyAIConfig } from '../services/AIConfigParser';
import { ChatAttachment } from '../services/ChatAttachment';

export class AgentModelBridge {
  private service: OpenAIChatService;
  private config: AIConfiguration;
  private outputTokens: number;
  private knowledgeImages: (() => Promise<ChatAttachment[]>) | undefined;
  constructor(service: OpenAIChatService, config: AIConfiguration, outputTokens: number = 3072,
    knowledgeImages?: () => Promise<ChatAttachment[]>) {
    this.service = service;
    this.config = copyAIConfig(config);
    this.outputTokens = outputTokens;
    this.knowledgeImages = knowledgeImages;
  }
  async complete(messagesJson: string, toolsJson: string, forcedTool: string = '', attachment?: ChatAttachment,
    imageAttachments?: ChatAttachment[], isCancelled: () => boolean = (): boolean => false): Promise<string> {
    const messages: AIChatMessage[] = JSON.parse(messagesJson) as AIChatMessage[];
    const tools: AIToolDefinition[] = JSON.parse(toolsJson) as AIToolDefinition[];
    const images: ChatAttachment[] | undefined = imageAttachments ?? (attachment === undefined ? await this.knowledgeImages?.() : undefined);
    if (isCancelled()) return '{"status":"cancelled","text":""}';
    return JSON.stringify(await this.service.complete(this.config, messages, tools, this.outputTokens, forcedTool, attachment, images));
  }
  cancel(): void { this.service.cancel(); }
}
