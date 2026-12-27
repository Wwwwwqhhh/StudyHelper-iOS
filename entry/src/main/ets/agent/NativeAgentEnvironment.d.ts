
// JS declarations cannot import .ets files; keep this structural wire boundary TS-only.
export interface NativeAgentPorts {
  complete(messagesJson: string, toolsJson: string, forcedTool?: string, attachmentKey?: string): Promise<string>;
  execute(toolName: string, argumentsJson: string, callId: string): Promise<string>;
  isCancelled(): boolean;
}
export interface NativeAgentGraph {
  runGraph(requestJson: string, ports: NativeAgentPorts): Promise<string>;
  runCourseGraph(requestJson: string, ports: NativeAgentPorts): Promise<string>;
  runHomeworkGraph(requestJson: string, ports: NativeAgentPorts): Promise<string>;
  runHomeworkAgent(requestJson: string, ports: NativeAgentPorts): Promise<string>;
  runWrongQuestionReviewGraph(requestJson: string, ports: NativeAgentPorts): Promise<string>;
  runWrongQuestionTitleGraph(requestJson: string, ports: NativeAgentPorts): Promise<string>;
}
export declare function loadAgentGraph(): Promise<NativeAgentGraph>;
