
export interface AgentRunRequest {
  runId: string;
  sessionId: string;
  userText: string;
  historyJson: string;
  toolsJson: string;
  nowDate: string;
  importIntent?: boolean;
  retrieveKnowledge?: boolean;
}
export interface AgentRunOutcome {
  runId: string;
  sessionId: string;
  status: string;
  text: string;
  actionJson: string;
  errorCode: string;
  modelCalls: number;
  toolCalls: number;
  entryModelCalls?: number;
}
export interface AgentRuntimePorts {
  complete(messagesJson: string, toolsJson: string, forcedTool?: string): Promise<string>;
  execute(toolName: string, argumentsJson: string, callId: string): Promise<string>;
  isCancelled(): boolean;
}
export interface AgentGraphModule {
  runGraph(requestJson: string, ports: AgentRuntimePorts): Promise<string>;
  runCourseGraph(requestJson: string, ports: AgentRuntimePorts): Promise<string>;
}
export interface AgentToolExecutor {
  execute(toolName: string, argumentsJson: string, callId: string): Promise<string>;
}
