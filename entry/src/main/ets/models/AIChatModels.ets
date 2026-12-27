
export interface AIChatMessage {
  role: string;
  content: string;
  tool_calls?: AIToolCall[];
  tool_call_id?: string;
  reasoning_content?: string;
}

export interface AIChatContentPart {
  type: string;
  text?: string;
  image_url?: AIChatImage;
  file?: AIChatFile;
}

export interface AIChatImage { url: string; }
export interface AIChatFile { filename: string; file_data: string; }

export interface AIChatInputMessage {
  role: string;
  content: string | AIChatContentPart[];
  tool_calls?: AIToolCall[];
  tool_call_id?: string;
  reasoning_content?: string;
}

export interface AIToolCall {
  id: string;
  type: string;
  function: AIToolFunction;
}

export interface AIToolFunction {

  name: string;
  arguments: string;
}

export interface AIJsonSchema {
  type: string;
  description?: string;
  properties?: Record<string, AIJsonSchema>;
  required?: string[];
  items?: AIJsonSchema;
  additionalProperties?: boolean;
  enum?: string[];
}

export interface AIToolDefinition {
  type: string;
  function: AIToolDefinitionFunction;
}

export interface AIToolDefinitionFunction {
  name: string;
  description: string;
  parameters: AIJsonSchema;
}

export interface AIChatResult {
  tutoringStateJson?: string;
  learningMistakesJson?: string;
  status: string; // success / error / busy / cancelled
  text: string;
  toolCalls?: AIToolCall[];
  reasoningContent?: string;
  errorCode?: string;
  retryable?: boolean;
}

export class AIHttpTransportError extends Error {
  nativeCode: number;
  constructor(nativeCode: number) {
    super('AI HTTP transport failed');
    this.nativeCode = nativeCode;
  }
}

export interface AIHttpRequest {

  method?: string;
  url: string;
  apiKey: string;
  body: string;
  upload?: AIFileUpload;
  connectTimeoutMs: number;
  readTimeoutMs: number;
}

export interface AIFileUpload {
  filename: string;
  mime: string;
  base64: string;
}

export interface AIHttpResponse {
  statusCode: number;
  body: string;
}

export interface AIHttpTransport {
  send(request: AIHttpRequest): Promise<AIHttpResponse>;
  cancel(): void;
}

export interface AICredentialProvider {
  getKey(credentialId: string): string | undefined;
}

export interface AICredentialWriter {
  save(credentialId: string, key: string): Promise<boolean>;
  remove(credentialId: string): Promise<void>;
  clear(): Promise<boolean>;
}

export interface AICompletionBody {
  model: string;
  messages: AIChatInputMessage[];
  stream: boolean;
  max_tokens: number;
  enable_thinking?: boolean;
  tools?: AIToolDefinition[];
  parallel_tool_calls?: boolean;
  tool_choice?: AIToolChoice;
}

export interface AIToolChoice { type: string; function: AIToolChoiceFunction; }
export interface AIToolChoiceFunction { name: string; }

export interface AICompletionMessage {
  role?: string;
  content?: string | null;
  tool_calls?: AIToolCall[] | null;
  reasoning_content?: string;
}

export interface AICompletionChoice {
  message: AICompletionMessage;
  finish_reason?: string;
}

export interface AICompletionResponse {
  choices: AICompletionChoice[];
}
