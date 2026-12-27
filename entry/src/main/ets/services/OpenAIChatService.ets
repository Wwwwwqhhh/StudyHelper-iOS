
import { AIConfiguration, AIModelProfile } from '../models/AIConfigModels';
import { AIChatMessage, AIChatResult, AIHttpTransport, AICredentialProvider, AICompletionBody, AICompletionResponse, AICompletionChoice, AIToolDefinition, AIToolCall, AIHttpTransportError, AIChatContentPart, AIChatInputMessage } from '../models/AIChatModels';
import { parseAIConfig } from './AIConfigParser';
import { ChatAttachment, imageInputRejection, isOfficeAttachment, supportsOfficeAttachments } from './ChatAttachment';
import { ExistingConnectionWebSearch, WebSearchResult } from './ExistingConnectionWebSearch';

interface UploadedChatFile { id?: string; }

function chatFailure(text: string, errorCode: string = '', retryable: boolean = false): AIChatResult {
  return errorCode.length === 0 ? { status: 'error', text: text } :
    { status: 'error', text: text, errorCode: errorCode, retryable: retryable };
}

export function courseNavigationTools(): AIToolDefinition[] {
  return [{ type: 'function', function: {
    name: 'open_course_import',
    description: '用户表达导入或重新导入教务课表的意愿时，提出导入动作卡片。用户点击后才打开网页，不会读取网页或保存课表。',
    parameters: { type: 'object', properties: {}, required: [], additionalProperties: false }
  } }];
}

function parseCompletion(body: string, tools: AIToolDefinition[]): AIChatResult {
  try {
    const response: AICompletionResponse = JSON.parse(body) as AICompletionResponse;


    if (response === null || typeof response !== 'object' || !Array.isArray(response.choices) ||
      response.choices.length === 0) {
      return chatFailure('模型没有返回可显示的文本，请检查模型与接口是否支持文本对话。');
    }
    const choice: AICompletionChoice = response.choices[0];


    if (choice !== null && typeof choice === 'object' && choice.message !== null &&
      typeof choice.message === 'object' && choice.message.tool_calls !== undefined &&
      choice.message.tool_calls !== null &&
      (!Array.isArray(choice.message.tool_calls) || choice.message.tool_calls.length > 0)) {


      if (choice.finish_reason === 'length' || choice.finish_reason === 'content_filter' ||
        !Array.isArray(choice.message.tool_calls) || choice.message.tool_calls.length !== 1 || tools.length === 0) {
        return chatFailure('模型工具响应不完整或调用数量无效，未执行任何操作。');
      }
      const call: AIToolCall = choice.message.tool_calls[0];



      if (call === null || typeof call !== 'object' || typeof call.id !== 'string' ||
        call.id.length === 0 || call.id.length > 200 || call.type !== 'function' ||
        call.function === null || typeof call.function !== 'object' ||
        typeof call.function.name !== 'string' || typeof call.function.arguments !== 'string' ||
        call.function.arguments.length > 250000 ||
        !tools.some((tool: AIToolDefinition): boolean => tool.function.name === call.function.name)) {
        return chatFailure('模型请求了无效或未开放的工具，未执行任何操作。');
      }
      return { status: 'tools', text: '', toolCalls: [call],
        reasoningContent: typeof choice.message.reasoning_content === 'string' ? choice.message.reasoning_content : undefined };
    }


    if (choice === null || typeof choice !== 'object' || choice.message === null ||
      typeof choice.message !== 'object' || typeof choice.message.content !== 'string' ||
      choice.message.content.trim().length === 0) {
      return chatFailure('模型没有返回可显示的文本，当前仅支持文本回复。');
    }


    if (choice.finish_reason === 'content_filter') {
      return chatFailure('模型服务没有提供这条问题的回答，请调整问题后再试。');
    }
    const suffix: string = choice.finish_reason === 'length' ? '\n\n（回答达到长度上限，可继续追问。）' : '';
    return { status: 'success', text: choice.message.content.trim() + suffix };
  } catch {
    return chatFailure('模型返回格式无法识别，请检查接口是否兼容 Chat Completions。');
  }
}

export class OpenAIChatService {
  private transport: AIHttpTransport;
  private credentials: AICredentialProvider;
  private cancellation: number = 0;

  constructor(transport: AIHttpTransport, credentials: AICredentialProvider) {
    this.transport = transport;
    this.credentials = credentials;
  }

  cancel(): void {

    this.cancellation += 1;
    this.transport.cancel();
  }

  searchWeb(config: AIConfiguration, query: string): Promise<WebSearchResult> {
    return new ExistingConnectionWebSearch(this.transport, this.credentials).search(config, query);
  }

  async complete(config: AIConfiguration, messages: AIChatMessage[],
    tools: AIToolDefinition[] = [], outputTokens: number = 1024, forcedTool: string = '',
    attachment?: ChatAttachment, imageAttachments?: ChatAttachment[]): Promise<AIChatResult> {

    const checked = parseAIConfig(JSON.stringify(config));


    if (checked.status !== 'configured' || checked.config === undefined) {
      return chatFailure('模型连接资料不完整或格式错误，请先检查配置文件。');
    }
    const active: AIModelProfile | undefined = checked.config.profiles.find(
      (profile: AIModelProfile): boolean => profile.id === checked.config?.activeProfile);


    if (active === undefined || active.protocol !== 'openai-chat-completions') {
      return chatFailure('当前只支持 OpenAI 兼容的 Chat Completions 协议，请检查 protocol。');
    }


    if (attachment?.mime?.startsWith('image/')) {
      const rejection: string = imageInputRejection(active);


      if (rejection.length > 0) return chatFailure(rejection, 'image_unsupported');
    }


    if (imageAttachments !== undefined && imageAttachments.length > 0) {
      const rejection: string = imageInputRejection(active);


      if (rejection.length > 0) return chatFailure(rejection, 'image_unsupported');


      if (imageAttachments.some((image: ChatAttachment): boolean => !image.mime?.startsWith('image/') ||
        typeof image.base64 !== 'string' || image.base64.length === 0)) return chatFailure('图片附件内容无效。', 'attachment_input');
    }
    const key: string | undefined = this.credentials.getKey(active.credentialId);


    if (key === undefined || key.trim().length === 0) {
      return chatFailure('尚未设置这个模型的 API Key，请打开连接设置。');
    }
    const requestCancellation: number = this.cancellation;
    const inputs: AIChatInputMessage[] = messages.slice();
    const body: AICompletionBody = { model: active.model, messages: inputs, stream: false, max_tokens: outputTokens };


    if (tools.length > 0) {
      body.tools = tools;
      body.parallel_tool_calls = false;


      if (forcedTool.length > 0) body.tool_choice = { type: 'function', function: { name: forcedTool } };
    }


    if (active.enableThinking !== undefined) {
      body.enable_thinking = active.enableThinking;
    }
    let uploadedId: string = '';
    const binary: boolean = attachment?.base64 !== undefined || (imageAttachments !== undefined && imageAttachments.length > 0);
    try {


      if (imageAttachments !== undefined && imageAttachments.length > 0) {
        let index: number = messages.length - 1;
        while (index >= 0 && messages[index].role !== 'user') index--;
        if (index < 0) return chatFailure('找不到这张图片对应的用户消息。', 'attachment_input');
        const parts: AIChatContentPart[] = [{ type: 'text', text: messages[index].content }];
        for (const image of imageAttachments) {
          if (image.text) parts.push({ type: 'text', text: image.text });
          parts.push({ type: 'image_url', image_url: { url: 'data:' + image.mime + ';base64,' + image.base64 } });
        }
        inputs[index] = { role: 'user', content: parts };
      } else if (attachment?.base64 !== undefined && attachment.mime !== undefined) {


        if (isOfficeAttachment(attachment)) {


          if (!supportsOfficeAttachments(active.baseUrl)) {
            return chatFailure('Word 和 PowerPoint 需要有文档接口权限的千问连接。当前连接可改发 PDF。', 'attachment_provider');
          }
          const uploaded = await this.transport.send({
            url: active.baseUrl + '/files', apiKey: key, body: '',
            upload: { filename: attachment.name, mime: attachment.mime, base64: attachment.base64 },
            connectTimeoutMs: checked.config.connectTimeoutMs, readTimeoutMs: 120000
          });


          if (uploaded.statusCode < 200 || uploaded.statusCode >= 300) {
            return chatFailure('千问文档上传失败（HTTP ' + uploaded.statusCode.toString() + '），请检查文档接口权限或稍后重试。',
              'attachment_upload');
          }
          const file: UploadedChatFile = JSON.parse(uploaded.body) as UploadedChatFile;


          if (typeof file?.id !== 'string' || !/^file-[a-zA-Z0-9_-]+$/.test(file.id)) {
            return chatFailure('文档接口没有返回有效的文件编号。', 'attachment_upload');
          }
          uploadedId = file.id;
          inputs.splice(1, 0, { role: 'system', content: 'fileid://' + uploadedId });
          body.model = 'qwen-doc-turbo';
          body.enable_thinking = undefined;
        } else {
          const index: number = inputs.length - 1;
          const data: string = 'data:' + attachment.mime + ';base64,' + attachment.base64;
          const part: AIChatContentPart = attachment.mime.startsWith('image/') ?
            { type: 'image_url', image_url: { url: data } } :
            { type: 'file', file: { filename: attachment.name, file_data: data } };
          inputs[index] = { role: 'user', content: [{ type: 'text', text: messages[index].content }, part] };
        }
      }


      if (requestCancellation !== this.cancellation) return { status: 'cancelled', text: '' };
      const response = await this.transport.send({
        url: active.baseUrl + '/chat/completions', apiKey: key, body: JSON.stringify(body),
        connectTimeoutMs: checked.config.connectTimeoutMs,
        readTimeoutMs: binary ? Math.max(120000, checked.config.readTimeoutMs) : checked.config.readTimeoutMs
      });



      if (response.statusCode === 401) {
        return chatFailure('认证失败，请在连接设置中检查或更换 API Key。', 'authentication');
      }


      if (response.statusCode === 403) {
        return chatFailure('当前账号无权调用该模型，请检查模型权限。', 'permission');
      }


      if (response.statusCode === 429) {
        return chatFailure('请求过于频繁或额度不足，请查看服务平台额度，稍后重试。', 'rate_limit', true);
      }


      if (binary && [400, 415, 422].includes(response.statusCode)) {
        return chatFailure(uploadedId.length > 0 ? '千问暂未能读取这份文档，请确认文件可正常打开，稍后再试。' :
          '当前模型未能读取附件，请确认模型支持该图片或 PDF 格式。', 'attachment_input');
      }


      if (response.statusCode < 200 || response.statusCode >= 300) {
        return chatFailure('模型请求失败（HTTP ' + response.statusCode.toString() + '），请检查模型配置或稍后再试。',
          response.statusCode >= 500 ? 'server' : 'http', response.statusCode >= 500);
      }
      const parsed: AIChatResult = parseCompletion(response.body, tools);


      if (parsed.status === 'error') { parsed.errorCode = 'model_response'; parsed.retryable = false; }
      return parsed;
    } catch (error) {


      if (error instanceof AIHttpTransportError) {


        if (error.nativeCode === 2300028) return chatFailure('等待模型响应超时，请稍后手动重试。', 'timeout', true);


        if (error.nativeCode === 2300005 || error.nativeCode === 2300006) {
          return chatFailure('无法解析模型服务地址，请检查网址和网络。', 'dns', true);
        }


        if (error.nativeCode === 2300007) return chatFailure('无法连接模型服务，请检查网络后重试。', 'connection', true);


        if ([2300058, 2300059, 2300060].includes(error.nativeCode)) {
          return chatFailure('模型服务的安全连接或证书校验失败，请检查接口配置。', 'tls');
        }
      }
      return chatFailure('模型请求传输失败，请检查网络后手动重试。', 'transport', true);
    } finally {


      if (uploadedId.length > 0) {
        try {
          await this.transport.send({ method: 'DELETE', url: active.baseUrl + '/files/' + uploadedId, apiKey: key,
            body: '', connectTimeoutMs: checked.config.connectTimeoutMs, readTimeoutMs: 5000 });
        } catch {
          // A cleanup failure does not replace a reply the service already returned.
        }
      }
    }
  }
}
