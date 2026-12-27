export interface NativeAgentPorts { complete(messagesJson: string, toolsJson: string, forcedTool?: string, attachmentKey?: string): Promise<string>; execute(toolName: string, argumentsJson: string, callId: string): Promise<string>; isCancelled(): boolean; }
export declare function runGraph(requestJson: string, ports: NativeAgentPorts): Promise<string>;
export declare function runCourseGraph(requestJson: string, ports: NativeAgentPorts): Promise<string>;
export declare function runHomeworkGraph(requestJson: string, ports: NativeAgentPorts): Promise<string>;
export declare function runHomeworkAgent(requestJson: string, ports: NativeAgentPorts): Promise<string>;
export declare function runWrongQuestionReviewGraph(requestJson: string, ports: NativeAgentPorts): Promise<string>;
export declare function runWrongQuestionTitleGraph(requestJson: string, ports: NativeAgentPorts): Promise<string>;
