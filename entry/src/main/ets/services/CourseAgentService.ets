import { AIConfiguration } from '../models/AIConfigModels';
import { copyAIConfig, isAIToolAllowed } from './AIConfigParser';
import { AIChatMessage, AIChatResult, AIToolDefinition } from '../models/AIChatModels';
import { CoursePageSnapshot, CourseAgentOutcome, CourseRecognitionOptions } from '../models/CourseAgentModels';
import { OpenAIChatService } from './OpenAIChatService';
import { courseExtractionTools, CourseRecognitionTools } from './CourseRecognitionTools';
import { courseRecognitionMessages } from './CourseRecognitionPrompt';
import { AgentGraphModule, AgentRuntimePorts } from '../agent/AgentModels';
import { loadAgentGraph } from '../agent/NativeAgentEnvironment';
import { CourseTaskBinding } from './CourseImportTaskService';
export { courseExtractionTools } from './CourseRecognitionTools';

interface CourseGraphRequest { messagesJson: string; toolsJson: string; taskId: string; runId: string; snapshotId: string; configVersion: string; }

class CourseRuntimePorts implements AgentRuntimePorts {
  requests: number = 0;
  private service: OpenAIChatService;
  private config: AIConfiguration;
  private tools: CourseRecognitionTools;
  private cancelled: () => boolean;
  private progress: (text: string) => void;
  private started: number;
  private options: CourseRecognitionOptions;
  private requestLimit: number;
  private expired: Promise<AIChatResult>;
  constructor(service: OpenAIChatService, config: AIConfiguration, tools: CourseRecognitionTools,
    cancelled: () => boolean, progress: (text: string) => void, started: number,
    options: CourseRecognitionOptions, expired: Promise<AIChatResult>) {
    this.service = service; this.config = config; this.tools = tools;
    this.cancelled = cancelled; this.progress = progress; this.started = started;
    this.options = options; this.expired = expired;
    this.requestLimit = Math.max(config.readTimeoutMs, options.readTimeoutMs);
  }
  isCancelled(): boolean { return this.cancelled(); }
  async complete(messagesJson: string, toolsJson: string): Promise<string> {


    if (this.isCancelled()) return JSON.stringify({ status: 'cancelled', text: '' });
    const remaining: number = this.options.totalTimeoutMs - (Date.now() - this.started);



    if (remaining < 1000) return JSON.stringify({ status: 'error', text: '本次识别已达到总等待上限，未保存。', errorCode: 'task_timeout', retryable: true });
    const config: AIConfiguration = copyAIConfig(this.config);
    config.readTimeoutMs = Math.min(this.requestLimit, remaining);
    config.connectTimeoutMs = Math.min(config.connectTimeoutMs, remaining);
    this.progress(this.tools.attempts > 0 ? '正在依据原文校验并修正候选…' : '正在通过工具读取并整理课表…');
    this.requests += 1;
    const result: AIChatResult = await Promise.race([this.service.complete(config,
      JSON.parse(messagesJson) as AIChatMessage[], JSON.parse(toolsJson) as AIToolDefinition[], 8192), this.expired]);


    if (Date.now() - this.started >= this.options.totalTimeoutMs) return JSON.stringify({ status: 'error',
      text: '本次识别已达到总等待上限，已停止且未保存。可稍后手动重试。', errorCode: 'task_timeout', retryable: true });
    return JSON.stringify(result);
  }
  async execute(name: string, args: string, callId: string): Promise<string> {


    if (this.isCancelled()) return JSON.stringify({ status: 'cancelled', text: '' });
    return JSON.stringify(this.tools.execute(name, args));
  }
}


export class CourseAgentService {
  private service: OpenAIChatService;
  private revision: number = 0;
  private loader: () => Promise<AgentGraphModule>;
  private cancelWait: (() => void) | undefined = undefined;
  private allowed: () => boolean;
  constructor(service: OpenAIChatService, loader: () => Promise<AgentGraphModule> = loadAgentGraph,
    allowed: () => boolean = (): boolean => true) {
    this.service = service; this.loader = loader;
    this.allowed = allowed;
  }
  cancel(): void {
    this.revision += 1;
    const stop = this.cancelWait;
    this.cancelWait = undefined;


    if (stop !== undefined) stop();
    this.service.cancel();
  }
  async recognize(config: AIConfiguration, snapshot: CoursePageSnapshot,
    progress: (text: string) => void,
    options: CourseRecognitionOptions = { readTimeoutMs: 120000, totalTimeoutMs: 300000 },
    binding?: CourseTaskBinding): Promise<CourseAgentOutcome> {
    const generation: number = ++this.revision;
    const active = config.profiles.find((profile): boolean => profile.id === config.activeProfile);


    if (active === undefined || !active.supportsToolCalling) return { status: 'error', text: '请先配置支持工具的模型，并在设置 → AI 工具权限中允许学伴调用工具。' };


    if (!isAIToolAllowed(active, 'open_course_import') || !this.allowed()) return {
      status: 'error', text: '请在设置 → AI 工具权限中开启导入课表。' };


    if (snapshot.coverage !== 'complete' || snapshot.issues.length > 0) return { status: 'error', text: '页面不能作为完整课表：' + (snapshot.issues.join('；') || '缺少完整学期范围说明，请切换完整课表视图') };


    if (![options.readTimeoutMs, options.totalTimeoutMs].every((value: number): boolean =>
      Number.isInteger(value) && value >= 1000 && value <= 300000)) return { status: 'error', text: '识别等待时间配置无效。', errorCode: 'configuration', retryable: false };
    const runConfig: AIConfiguration = copyAIConfig(config);
    const frozen: CoursePageSnapshot = JSON.parse(JSON.stringify(snapshot)) as CoursePageSnapshot;
    const tools: CourseRecognitionTools = new CourseRecognitionTools(frozen);
    const started: number = Date.now();
    let timer: number = -1;
    let timedOut: boolean = false;
    const expired: Promise<AIChatResult> = new Promise<AIChatResult>((resolve: (answer: AIChatResult) => void): void => {
      timer = setTimeout(() => {
        timedOut = true;


        if (generation === this.revision) this.service.cancel();
        resolve({ status: 'error', text: '本次识别等待时间已达到上限，已停止且未保存。可稍后手动重试。', errorCode: 'task_timeout', retryable: true });
      }, options.totalTimeoutMs);
    });
    let result: CourseAgentOutcome = { status: 'error', text: '课表框架加载或执行失败，未保存。', errorCode: 'runtime' };
    const cancelledAnswer: Promise<CourseAgentOutcome> = new Promise<CourseAgentOutcome>((resolve: (answer: CourseAgentOutcome) => void): void => {
      this.cancelWait = (): void => { resolve({ status: 'cancelled', text: '' }); };
    });
    const ports: CourseRuntimePorts = new CourseRuntimePorts(this.service, runConfig, tools,
      (): boolean => generation !== this.revision || !this.allowed(), progress, started, options, expired);
    try {
      const execute = async (): Promise<CourseAgentOutcome> => {
        const graph: AgentGraphModule = await this.loader();


        if (generation !== this.revision) return { status: 'cancelled', text: '' };
        const request: CourseGraphRequest = { messagesJson: JSON.stringify(courseRecognitionMessages()), toolsJson: JSON.stringify(courseExtractionTools()),
          taskId: binding?.taskId || frozen.requestId, runId: binding?.runId || frozen.requestId + '-r' + generation.toString(),
          snapshotId: frozen.requestId, configVersion: binding?.configVersion || JSON.stringify(runConfig) };
        const answer: CourseAgentOutcome = JSON.parse(await graph.runCourseGraph(JSON.stringify(request), ports)) as CourseAgentOutcome;


        if (answer.runId !== request.runId || answer.taskId !== request.taskId) return { status: 'error', text: '识别结果不属于本次任务，已忽略。', errorCode: 'runtime_identity' };
        return generation !== this.revision || !this.allowed() ? { status: 'cancelled', text: '' } : answer;
      };
      result = await Promise.race([execute(), cancelledAnswer, expired.then((answer: AIChatResult): CourseAgentOutcome => {
        return { status: answer.status, text: answer.text, errorCode: answer.errorCode, retryable: answer.retryable };
      })]);
      result.requests = ports.requests;
      return result;
    } catch { return generation !== this.revision ? { status: 'cancelled', text: '' } : result; }
    finally {
      clearTimeout(timer);


      if (generation === this.revision) this.cancelWait = undefined;
      console.info('Course recognition: ' + JSON.stringify({ requestId: frozen.requestId, requests: ports.requests,
        runId: binding?.runId || frozen.requestId + '-r' + generation.toString(), readBlocks: tools.readIds.length,
        validationAttempts: tools.attempts, elapsedMs: Date.now() - started, timedOut: timedOut, errorCode: result.errorCode || '' }));
    }
  }
}
