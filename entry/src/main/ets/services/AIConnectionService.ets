import { AIConfiguration, AIModelProfile } from '../models/AIConfigModels';
import { AICredentialWriter, AIHttpTransport, AIHttpTransportError } from '../models/AIChatModels';
import { AIConfigService } from './AIConfigService';
import { AI_TOOL_NAMES, parseAIConfig } from './AIConfigParser';

export interface AIConnectionResult {
  status: string; // success / error / cancelled
  message: string;
  models: string[];
}

interface AIListedModel {
  id: string;
  input_modalities?: string[];
  architecture?: AIModelArchitecture;
}

interface AIModelArchitecture { input_modalities?: string[]; }

interface AIConnectionTestMessage { role: string; content: string; }
interface AIConnectionTestRequest { model: string; messages: AIConnectionTestMessage[]; stream: boolean; }
interface AIConnectionTestChoice { message?: AIConnectionTestMessage; }
interface AIConnectionTestResponse { choices?: AIConnectionTestChoice[]; error?: Object; }

interface AIModelsResponse {
  data: AIListedModel[];
}

interface AIAuthenticationError {
  message?: string;
  code?: string;
}

interface AIAuthenticationResponse {
  error?: AIAuthenticationError;
}


function authenticationMessage(statusCode: number, body: string): string {
  const prefix: string = '模型列表认证失败（HTTP ' + statusCode.toString() + '）：';
  let message: string = '';
  let code: string = '';
  try {


    if (body.length <= 65536) {
      const parsed: AIAuthenticationResponse = JSON.parse(body) as AIAuthenticationResponse;


      if (parsed !== null && typeof parsed === 'object' && parsed.error !== null &&
        typeof parsed.error === 'object') {


        if (typeof parsed.error.message === 'string') message = parsed.error.message.toLowerCase();


        if (typeof parsed.error.code === 'string') code = parsed.error.code.toLowerCase();
      }
    }
  } catch {

  }


  if (message.includes("didn't provide an api key") || message.includes('missing api key') ||
    message.includes('no api key provided')) {
    return prefix + '服务端报告未收到 API Key。需要排查认证头是否被网关或重定向移除。';
  }


  if (code === 'accessdenied' || code === 'permission_denied' || code === 'insufficient_permissions' ||
    message.includes('does not have permission') || message.includes('access denied')) {
    return prefix + '服务端拒绝访问此接口，需要确认模型列表接口的权限或访问限制。';
  }


  if (code === 'invalid_api_key' || code === 'invalidapikey' ||
    message.includes('incorrect api key') || message.includes('invalid api key')) {
    return prefix + '服务端不接受本次请求中的密钥。需比较可用客户端与 App 实际使用的地址和认证方式。';
  }


  if (statusCode === 403) return prefix + '服务端拒绝访问模型列表，尚不能确定是接口权限还是网关限制。';
  return prefix + '服务端未通过本次认证，尚不能确定是密钥、认证头传递还是接口限制。';
}

function connectionResult(status: string, message: string, models: string[] = []): AIConnectionResult {
  return { status: status, message: message, models: models };
}

function connectionConfiguration(baseUrl: string, model: string, credentialId: string): AIConfiguration {
  return {
    schemaVersion: 1, activeProfile: 'runtime', connectTimeoutMs: 15000, readTimeoutMs: 60000,
    profiles: [{ id: 'runtime', displayName: model, provider: '自定义接口',
      protocol: 'openai-chat-completions', baseUrl: baseUrl, model: model, credentialId: credentialId,
      supportsAudioInput: false, supportsToolCalling: false }]
  };
}

export function normalizeAIBaseUrl(url: string): string | undefined {

  const baseUrl: string = url.trim().replace(/\/+$/, '').replace(/\/(chat\/completions|models)$/, '');


  if (baseUrl.length === 0 || baseUrl.length > 2048) {
    return undefined;
  }
  return parseAIConfig(JSON.stringify(connectionConfiguration(baseUrl, 'validation', 'validation')))
    .status === 'configured' ? baseUrl : undefined;
}

export class AIConnectionService {
  private transport: AIHttpTransport;
  private config: AIConfigService;
  private credentials: AICredentialWriter;
  private generation: number = 0;
  private models: string[] = [];
  private imageInputs: Map<string, boolean> = new Map();
  private discoveredUrl: string = '';
  private discoveredInputUrl: string = '';
  private discoveredKey: string = '';
  private saving: boolean = false;
  private credentialSequence: number = 0;

  constructor(transport: AIHttpTransport, config: AIConfigService, credentials: AICredentialWriter) {
    this.transport = transport;
    this.config = config;
    this.credentials = credentials;
  }

  cancel(): void {

    this.generation += 1;
    this.transport.cancel();
    this.models = [];
    this.imageInputs.clear();
    this.discoveredUrl = '';
    this.discoveredInputUrl = '';
    this.discoveredKey = '';
  }

  async clear(): Promise<AIConnectionResult> {


    if (this.saving) {
      return connectionResult('error', '正在保存连接设置，请稍后重试。');
    }
    this.saving = true;
    this.cancel();
    try {



      if (!await this.config.clearConfiguration()) {
        return connectionResult('error', '无法清空已保存的连接配置，请重试。');
      }


      if (!await this.credentials.clear()) {
        return connectionResult('error', '连接已停用，但密钥清理未完成，请再次点击清空。');
      }
      return connectionResult('success', '连接配置已清空');
    } catch {
      return connectionResult('error', '清空未完成，请重试。');
    } finally {
      this.saving = false;
    }
  }

  async testConnection(url: string, apiKey: string, model: string): Promise<AIConnectionResult> {
    const generation: number = this.generation;
    const baseUrl: string | undefined = normalizeAIBaseUrl(url);
    const key: string = apiKey.trim();
    if (baseUrl === undefined) return connectionResult('error', '请输入有效的 HTTPS API 地址。');
    if (key.length === 0 || key.length > 2048 || /\s/.test(key)) {
      return connectionResult('error', '请输入 API Key，密钥中不能包含空格或换行。');
    }
    if (!model) return connectionResult('error', '请先获取模型列表并选择一个聊天模型。');
    const resolvedUrl: string = this.discoveredInputUrl === baseUrl && this.discoveredKey === key ?
      this.discoveredUrl : baseUrl;
    const body: AIConnectionTestRequest = {
      model: model, messages: [{ role: 'user', content: 'Reply with only OK.' }], stream: false
    };
    try {
      const response = await this.transport.send({
        url: resolvedUrl + '/chat/completions', apiKey: key, body: JSON.stringify(body),
        connectTimeoutMs: 15000, readTimeoutMs: 30000
      });
      if (generation !== this.generation) return connectionResult('cancelled', '');
      const status: number = response.statusCode;
      if (status === 401) return connectionResult('error', '认证失败（HTTP 401），请检查 API Key 是否正确或已失效。');
      if (status === 403) return connectionResult('error', '访问被拒绝（HTTP 403），请检查当前模型的调用权限。');
      if (status === 404) return connectionResult('error', '接口或模型未找到（HTTP 404），请检查 API URL 和当前模型。');
      if (status === 429) return connectionResult('error', '请求限流或额度不足（HTTP 429）。');
      if (status < 200 || status >= 300) {
        return connectionResult('error', '请求失败（HTTP ' + status.toString() + '），请检查接口和模型配置。');
      }
      try {
        const result: AIConnectionTestResponse = JSON.parse(response.body) as AIConnectionTestResponse;
        const content: string | undefined = Array.isArray(result?.choices) ? result.choices[0]?.message?.content : undefined;
        if (!result?.error && typeof content === 'string' && content.trim().length > 0) {
          return connectionResult('success', '连接成功，当前模型可以正常回复。');
        }
      } catch {
        // 只显示本地错误说明，避免原样展示服务返回的内容。
      }
      return connectionResult('error', '接口已响应，但未返回可用的聊天回复。');
    } catch (error) {
      if (generation !== this.generation) return connectionResult('cancelled', '');
      if (error instanceof AIHttpTransportError && error.nativeCode === 2300028) {
        return connectionResult('error', '连接超时，请检查网络和 API URL。');
      }
      return connectionResult('error', '无法连接，请检查网络和 API URL。');
    }
  }

  async discover(url: string, apiKey: string): Promise<AIConnectionResult> {
    this.cancel();
    const generation: number = this.generation;
    const baseUrl: string | undefined = normalizeAIBaseUrl(url);
    const key: string = apiKey.trim();


    if (baseUrl === undefined) {
      return connectionResult('error', '请输入有效的 HTTPS API 地址，不要包含账号、密钥或查询参数。');
    }


    if (key.length === 0 || key.length > 2048 || /\s/.test(key)) {
      return connectionResult('error', '请输入 API Key，密钥中不能包含空格或换行。');
    }
    try {
      let resolvedUrl: string = baseUrl;
      let response = await this.transport.send({ method: 'GET', url: resolvedUrl + '/models',
        apiKey: key, body: '', connectTimeoutMs: 15000, readTimeoutMs: 30000 });


      if (generation !== this.generation) {
        return connectionResult('cancelled', '');
      }




      if ((response.statusCode === 404 || response.statusCode === 405) && !/\/v\d+(?:beta\d*)?$/.test(baseUrl)) {
        resolvedUrl = baseUrl + '/v1';
        response = await this.transport.send({ method: 'GET', url: resolvedUrl + '/models',
          apiKey: key, body: '', connectTimeoutMs: 15000, readTimeoutMs: 30000 });


        if (generation !== this.generation) {
          return connectionResult('cancelled', '');
        }
      }


      if (response.statusCode === 401 || response.statusCode === 403) {
        const message: string = authenticationMessage(response.statusCode, response.body);
        console.info('AI model discovery: ' + message);
        return connectionResult('error', message);
      }


      if (response.statusCode === 404 || response.statusCode === 405) {
        return connectionResult('error', '接口没有提供模型列表，请检查 API 基础地址是否正确。');
      }


      if (response.statusCode === 429) {
        return connectionResult('error', '请求过于频繁或额度不足，请稍后重试。');
      }


      if (response.statusCode < 200 || response.statusCode >= 300) {
        return connectionResult('error', '模型服务暂时不可用，请稍后重试。');
      }


      if (response.body.length > 2000000) {
        return connectionResult('error', '模型列表过大，无法读取。');
      }
      let responseBody: AIModelsResponse;
      try {
        responseBody = JSON.parse(response.body) as AIModelsResponse;
      } catch {
        return connectionResult('error', '模型列表接口已响应，但返回的不是有效 JSON，请检查该服务的模型列表接口。');
      }


      if (responseBody === null || typeof responseBody !== 'object' || !Array.isArray(responseBody.data)) {
        return connectionResult('error', '返回格式无法识别，该地址需要支持 OpenAI 兼容的模型列表。');
      }
      const models: string[] = [];
      for (const model of responseBody.data) {


        if (model !== null && typeof model === 'object' && typeof model.id === 'string' &&
          model.id.trim().length > 0 && model.id.length <= 512 && !/[\r\n\x00]/.test(model.id) &&
          models.indexOf(model.id.trim()) < 0) {
          models.push(model.id.trim());
          const inputs: string[] | undefined = model.input_modalities ?? model.architecture?.input_modalities;


          if (Array.isArray(inputs) && inputs.length > 0) {
            this.imageInputs.set(model.id.trim(), inputs.includes('image'));
          }
        }
      }


      if (models.length === 0) {
        return connectionResult('error', '这个接口未返回可选择的模型，请检查账号权限。');
      }
      this.models = models.sort();
      this.discoveredUrl = resolvedUrl;
      this.discoveredInputUrl = baseUrl;
      this.discoveredKey = key;
      return connectionResult('success', '请选择支持文本对话的模型', this.models.slice());
    } catch (error) {


      if (generation !== this.generation) return connectionResult('cancelled', '');


      if (error instanceof AIHttpTransportError) {
        const code: number = error.nativeCode;
        const suffix: string = '（错误码 ' + code.toString() + '）';


        if (code === 2300028) return connectionResult('error', '获取模型列表超时' + suffix + '。请求未在时限内完成，请检查设备网络或代理连通性。');


        if (code === 2300005 || code === 2300006) return connectionResult('error', '无法解析模型服务域名' + suffix + '，请检查设备的 DNS 或代理网络。');


        if (code === 2300007) return connectionResult('error', '无法连接模型服务' + suffix + '，请检查设备网络或代理连通性。');


        if ([2300058, 2300059, 2300060].includes(code)) return connectionResult('error', '模型服务证书或 TLS 连接校验失败' + suffix + '，请检查设备时间和服务证书。');
        return connectionResult('error', '模型列表网络请求失败' + suffix + '，请根据错误码检查设备网络。');
      }
      return connectionResult('error', '无法获取模型列表，请检查网络、API 地址及接口返回格式。');
    }
  }

  async setToolPermission(name: string, enabled: boolean): Promise<AIConnectionResult> {


    if (!AI_TOOL_NAMES.includes(name)) return connectionResult('error', '工具权限不存在。');
    return this.saveToolSettings(name, enabled);
  }

  async setCourseTools(enabled: boolean): Promise<AIConnectionResult> {
    return this.saveToolSettings('', enabled);
  }

  private async saveToolSettings(name: string, enabled: boolean): Promise<AIConnectionResult> {


    if (this.saving) return connectionResult('error', '正在保存连接设置，请稍后重试。');
    const next: AIConfiguration | undefined = this.config.getResult().config;
    const active: AIModelProfile | undefined = next?.profiles.find(
      (profile: AIModelProfile): boolean => profile.id === next?.activeProfile);


    if (this.config.getResult().status !== 'configured' || next === undefined || active === undefined) {
      return connectionResult('error', '请先保存模型连接，再开启学伴工具。');
    }
    this.saving = true;
    try {


      if (name.length === 0) active.supportsToolCalling = enabled;
      else {


        if (active.toolPermissions === undefined) active.toolPermissions = {};
        active.toolPermissions[name] = enabled;
      }


      if (!await this.config.saveConfiguration(next)) {
        return connectionResult('error', '工具权限保存失败，原设置保留，请重试。');
      }
      return connectionResult('success', '工具权限已保存');
    } catch {
      return connectionResult('error', '工具权限保存失败，原设置保留，请重试。');
    } finally { this.saving = false; }
  }

  async select(url: string, apiKey: string, model: string, courseTools: boolean = false): Promise<AIConnectionResult> {


    if (this.saving || normalizeAIBaseUrl(url) !== this.discoveredInputUrl ||
      apiKey.trim() !== this.discoveredKey || this.models.indexOf(model) < 0) {
      return connectionResult('error', '请先使用当前地址和密钥重新获取模型列表。');
    }
    this.saving = true;
    this.credentialSequence += 1;

    const credentialId: string = 'runtime-' + Date.now().toString() + '-' + this.credentialSequence.toString();
    try {
      const next: AIConfiguration = connectionConfiguration(this.discoveredUrl, model, credentialId);
      next.profiles[0].supportsToolCalling = courseTools;
      const imageInput: boolean | undefined = this.imageInputs.get(model);


      if (imageInput !== undefined) next.profiles[0].supportsImageInput = imageInput;
      const previousActive: AIModelProfile | undefined = this.config.getActiveProfile();


      if (previousActive?.toolPermissions !== undefined) next.profiles[0].toolPermissions = previousActive.toolPermissions;


      if (imageInput === undefined && previousActive?.baseUrl === this.discoveredUrl && previousActive.model === model) {
        next.profiles[0].supportsImageInput = previousActive.supportsImageInput;
      }
      const previous = this.config.getResult().config;


      if (previous !== undefined) {
        next.connectTimeoutMs = previous.connectTimeoutMs;
        next.readTimeoutMs = previous.readTimeoutMs;
        const active: AIModelProfile | undefined = this.config.getActiveProfile();


        if (active?.baseUrl === this.discoveredUrl && active.model === model && active.enableThinking !== undefined) {
          next.profiles[0].enableThinking = active.enableThinking;
        }
      }


      if (!await this.credentials.save(credentialId, apiKey.trim())) {
        return connectionResult('error', '无法保存密钥，原模型配置继续保留，请重试。');
      }


      if (!await this.config.saveConfiguration(next)) {
        await this.credentials.remove(credentialId);
        return connectionResult('error', '无法写入模型配置，原模型配置继续保留，请重试。');
      }



      if (previousActive !== undefined && previousActive.credentialId.startsWith('runtime-')) {
        try {
          await this.credentials.remove(previousActive.credentialId);
        } catch {

        }
      }
      return connectionResult('success', '模型配置已保存');
    } catch {
      return connectionResult('error', '保存失败，原模型配置继续保留，请重试。');
    } finally {
      this.saving = false;
    }
  }
}
