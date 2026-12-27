import { AIToolDefinition } from '../models/AIChatModels';
import { AgentToolExecutor } from './AgentModels';

interface RegisteredAgentTool {
  definition: AIToolDefinition;
  executor: AgentToolExecutor;
}
interface CourseImportActionData { toolName: string; callId: string; }

export class AgentToolRegistry implements AgentToolExecutor {
  private tools: Map<string, RegisteredAgentTool> = new Map<string, RegisteredAgentTool>();
  private allowed: (name: string) => boolean;

  constructor(allowed: (name: string) => boolean = (): boolean => true) { this.allowed = allowed; }

  register(definition: AIToolDefinition, executor: AgentToolExecutor): void {
    const name: string = definition.function.name;
    if (!this.allowed(name)) return;
    if (this.tools.has(name)) throw new Error('Duplicate agent tool');
    this.tools.set(name, { definition: definition, executor: executor });
  }

  definitions(): AIToolDefinition[] {
    const definitions: AIToolDefinition[] = [];
    this.tools.forEach((tool: RegisteredAgentTool): void => { definitions.push(tool.definition); });
    return definitions;
  }

  async execute(name: string, args: string, callId: string): Promise<string> {

    if (!this.allowed(name)) return '{"status":"error","data":null,"message":"工具权限已关闭，请在设置 → AI 工具权限中开启。","actionId":""}';
    const tool: RegisteredAgentTool | undefined = this.tools.get(name);
    if (tool === undefined) return '{"status":"error","data":null,"message":"该工具未开放。","actionId":""}';
    const result: string = await tool.executor.execute(name, args, callId);
    if (!this.allowed(name)) return '{"status":"error","data":null,"message":"工具权限已关闭。","actionId":""}';
    return result;
  }
}



export class CourseImportActionTool implements AgentToolExecutor {
  async execute(name: string, args: string, callId: string): Promise<string> {
    let valid: boolean = false;
    try {
      const value: Object = JSON.parse(args) as Object;
      valid = value !== null && typeof value === 'object' && !Array.isArray(value) && Object.keys(value).length === 0;
    } catch { valid = false; }
    if (!['open_course_import','open_homework_sync'].includes(name) || !valid || callId.length === 0) {
      return '{"status":"error","data":null,"message":"导入工具参数无效，未执行操作。","actionId":""}';
    }
    const data: CourseImportActionData = { toolName: name, callId: callId };
    return JSON.stringify({ status: 'waiting_user', data: data,
      message: name==='open_homework_sync' ? '正在启动学习通作业 Agent。' : '请确认导入卡片，再自行登录教务网页并进入课表。', actionId: callId });
  }
}
