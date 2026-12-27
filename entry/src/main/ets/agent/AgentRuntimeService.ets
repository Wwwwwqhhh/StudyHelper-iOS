import { AgentRunRequest, AgentRunOutcome, AgentGraphModule, AgentRuntimePorts, AgentToolExecutor } from './AgentModels';
import { AgentModelBridge } from './AgentModelBridge';

class NativeRuntimePorts implements AgentRuntimePorts {
  private bridge: AgentModelBridge;
  private executor: AgentToolExecutor;
  private cancelled: () => boolean;
  constructor(bridge: AgentModelBridge, executor: AgentToolExecutor, cancelled: () => boolean) {
    this.bridge = bridge; this.executor = executor; this.cancelled = cancelled;
  }
  complete(messages: string, tools: string, forcedTool: string = ''): Promise<string> {
    return this.bridge.complete(messages, tools, forcedTool, undefined, undefined, this.cancelled);
  }
  execute(name: string, args: string, callId: string): Promise<string> {
    if (this.cancelled()) return Promise.resolve('{"status":"error","message":"任务已取消","data":"","actionId":""}');
    return this.executor.execute(name, args, callId);
  }
  isCancelled(): boolean { return this.cancelled(); }
}

export class AgentRuntimeService {

  private bridge: AgentModelBridge;
  private graph: AgentGraphModule;
  private executor: AgentToolExecutor;
  private revision: number = 0;
  private activeId: string = '';
  constructor(bridge: AgentModelBridge, graph: AgentGraphModule, executor: AgentToolExecutor) {
    this.bridge = bridge; this.graph = graph; this.executor = executor;
  }
  cancel(runId: string): void {
    if (this.activeId !== runId) return;
    this.revision += 1;
    this.bridge.cancel();
  }
  private outcome(request: AgentRunRequest, status: string, text: string, code: string): AgentRunOutcome {
    return { runId: request.runId, sessionId: request.sessionId, status: status, text: text,
      actionJson: '', errorCode: code, modelCalls: 0, toolCalls: 0 };
  }
  async run(request: AgentRunRequest): Promise<AgentRunOutcome> {
    if (this.activeId.length > 0) return this.outcome(request, 'error', '当前任务尚未结束。', 'busy');
    this.activeId = request.runId;
    const generation: number = ++this.revision;
    const ports: AgentRuntimePorts = new NativeRuntimePorts(this.bridge, this.executor, (): boolean => generation !== this.revision);
    try {
      const result: AgentRunOutcome = JSON.parse(await this.graph.runGraph(JSON.stringify(request), ports)) as AgentRunOutcome;
      if (result.runId !== request.runId || result.sessionId !== request.sessionId) {

        return this.outcome(request, generation !== this.revision ? 'cancelled' : 'error', '任务返回与当前会话不一致，已忽略。', 'runtime_identity');
      }
      if (generation !== this.revision) {
        result.status = 'cancelled'; result.text = ''; result.actionJson = ''; result.errorCode = '';
      }
      return result;
    } catch {
      return this.outcome(request, generation !== this.revision ? 'cancelled' : 'error', '任务执行失败，请重试。', 'runtime');
    } finally { this.activeId = ''; }
  }
}
