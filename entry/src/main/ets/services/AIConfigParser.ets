import { AIConfiguration, AIConfigResult, AIModelProfile } from '../models/AIConfigModels';

export const AI_TOOL_NAMES: string[] = ['query_schedule', 'query_homework', 'open_course_import', 'open_homework_sync', 'web_search', 'search_course_knowledge', 'query_learning_notebook'];

export function isAIToolAllowed(profile: AIModelProfile | undefined, name: string): boolean {

  return profile?.supportsToolCalling === true && AI_TOOL_NAMES.includes(name) && profile.toolPermissions?.[name] !== false;
}

function isText(value: string): boolean {
  return typeof value === 'string';
}

function validTimeout(value: number): boolean {
  return Number.isInteger(value) && value >= 1000 && value <= 300000;
}

function validAddress(profile: AIModelProfile): boolean {
  const original: string = profile.baseUrl.trim();


  if (original.length === 0) {
    return true;
  }
  const address: string = original.replace(/\/+$/, '');

  const match: RegExpMatchArray | null = address.match(
    /^https:\/\/([A-Za-z0-9.-]+)(?::([0-9]{1,5}))?(\/[^\s?#@\\]*)?$/);


  if (match === null) {
    return false;
  }
  const labels: string[] = match[1].split('.');


  if (!labels.every((label: string): boolean =>
    /^[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?$/.test(label))) {
    return false;
  }


  if (/^[0-9.]+$/.test(match[1]) && (labels.length !== 4 ||
    !labels.every((label: string): boolean => Number(label) <= 255))) {
    return false;
  }


  if (match[2] !== undefined && (Number(match[2]) < 1 || Number(match[2]) > 65535)) {
    return false;
  }

  const segments: string[] = [];
  for (const segment of (match[3] === undefined ? '' : match[3]).split('/')) {
    const decoded: string = decodeURIComponent(segment);


    if (decoded === '..') {
      segments.pop();
    } else if (decoded !== '.' && segment.length > 0) {
      segments.push(segment);
    }
  }
  return profile.protocol.trim() !== 'openai-chat-completions' ||
    !('/' + segments.join('/')).endsWith('/chat/completions');
}

function validProfile(profile: AIModelProfile): boolean {


  if (profile === null || typeof profile !== 'object' || Array.isArray(profile)) {
    return false;
  }


  if (profile.toolPermissions !== undefined && (profile.toolPermissions === null ||
    typeof profile.toolPermissions !== 'object' || Array.isArray(profile.toolPermissions) ||
    !Object.keys(profile.toolPermissions).every((name: string): boolean =>
      AI_TOOL_NAMES.includes(name) && typeof profile.toolPermissions?.[name] === 'boolean'))) return false;


  if (!isText(profile.id) || !isText(profile.displayName) || !isText(profile.provider) ||
    !isText(profile.protocol) || !isText(profile.baseUrl) || !isText(profile.model) ||
    !isText(profile.credentialId) || typeof profile.supportsAudioInput !== 'boolean' ||
    typeof profile.supportsToolCalling !== 'boolean' ||
    (profile.supportsImageInput !== undefined && typeof profile.supportsImageInput !== 'boolean') ||
    (profile.enableThinking !== undefined && typeof profile.enableThinking !== 'boolean')) {
    return false;
  }
  return profile.id.trim().length > 0 && profile.displayName.trim().length > 0 && validAddress(profile);
}


export function copyAIConfig(config: AIConfiguration): AIConfiguration {
  const profiles: AIModelProfile[] = config.profiles.map((profile: AIModelProfile): AIModelProfile => {
    const copied: AIModelProfile = {
      id: profile.id.trim(), displayName: profile.displayName.trim(),
      provider: profile.provider.trim(), protocol: profile.protocol.trim(),
      baseUrl: profile.baseUrl.trim().replace(/\/+$/, ''), model: profile.model.trim(),
      credentialId: profile.credentialId.trim(), supportsAudioInput: profile.supportsAudioInput,
      supportsToolCalling: profile.supportsToolCalling
    };


    if (profile.enableThinking !== undefined) {
      copied.enableThinking = profile.enableThinking;
    }


    if (profile.supportsImageInput !== undefined) {
      copied.supportsImageInput = profile.supportsImageInput;
    }


    if (profile.toolPermissions !== undefined) {
      const permissions: Record<string, boolean> = {};
      Object.keys(profile.toolPermissions).forEach((name: string): void => { permissions[name] = profile.toolPermissions![name]; });
      copied.toolPermissions = permissions;
    }
    return copied;
  });
  return {
    schemaVersion: config.schemaVersion, activeProfile: config.activeProfile.trim(),
    connectTimeoutMs: config.connectTimeoutMs, readTimeoutMs: config.readTimeoutMs, profiles: profiles
  };
}

function invalidConfig(): AIConfigResult {

  return { status: 'invalid', message: '模型配置格式错误，请检查字段、地址和配置编号' };
}

export function parseAIConfig(text: string): AIConfigResult {

  try {
    const value: AIConfiguration = JSON.parse(text) as AIConfiguration;


    if (value === null || typeof value !== 'object' || Array.isArray(value) ||
      value.schemaVersion !== 1 || !isText(value.activeProfile) ||
      !validTimeout(value.connectTimeoutMs) || !validTimeout(value.readTimeoutMs) ||
      !Array.isArray(value.profiles) || value.profiles.length === 0) {
      return invalidConfig();
    }
    const ids: string[] = [];
    for (const profile of value.profiles) {


      if (!validProfile(profile) || ids.indexOf(profile.id.trim()) >= 0) {
        return invalidConfig();
      }
      ids.push(profile.id.trim());
    }
    const config: AIConfiguration = copyAIConfig(value);
    const active: AIModelProfile | undefined = config.profiles.find(
      (profile: AIModelProfile): boolean => profile.id === config.activeProfile);


    if (active === undefined) {
      return invalidConfig();
    }
    const complete: boolean = active.provider.length > 0 && active.protocol.length > 0 &&
      active.baseUrl.length > 0 && active.model.length > 0 && active.credentialId.length > 0;
    return {
      status: complete ? 'configured' : 'unconfigured',
      message: complete ? '模型连接资料已填写，尚未验证 API' : '尚未填写完整的模型连接资料',
      config: config
    };
  } catch {
    return invalidConfig();
  }
}
