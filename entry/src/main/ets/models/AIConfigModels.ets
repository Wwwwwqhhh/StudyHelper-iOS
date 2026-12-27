

export interface AIModelProfile {
  id: string;
  displayName: string;
  provider: string;
  protocol: string;
  baseUrl: string;
  model: string;
  credentialId: string;
  supportsAudioInput: boolean;
  supportsToolCalling: boolean;
  toolPermissions?: Record<string, boolean>;
  supportsImageInput?: boolean;

  enableThinking?: boolean;
}

export interface AIConfiguration {

  schemaVersion: number;
  activeProfile: string;
  connectTimeoutMs: number;
  readTimeoutMs: number;
  profiles: AIModelProfile[];
}

export interface AIConfigResult {
  // loading / unconfigured / configured / invalid / read-error

  status: string;
  message: string;
  config?: AIConfiguration;
}

export interface AIConfigReader {
  readConfigText(): Promise<string>;
}


export interface AIConfigPersistence {
  readConfigText(): Promise<string | undefined>;
  saveConfigText(text: string): Promise<void>;
}
