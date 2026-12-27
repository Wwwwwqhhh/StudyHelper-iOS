import { AIToolDefinition, AIJsonSchema } from '../models/AIChatModels';
import { TutoringState, parseTutoringState } from '../models/TutoringModels';
import { AgentToolExecutor } from './AgentModels';
import { WebSearchResult, WebSearchSource } from '../services/ExistingConnectionWebSearch';

interface TutoringSearchQuery { query: string; }
export function tutoringWebSearchTool(): AIToolDefinition {
  const properties: Record<string, AIJsonSchema> = {};
  properties['query'] = { type: 'string', description: '需要核实的知识、最新资料或权威出处，最多500字符，不包含无关个人资料。' };
  return { type: 'function', function: { name: 'web_search',
    description: '需要核实事实、查找资料或用户要求联网时自主调用。复用已有模型服务内置搜索；基础知识无需每轮查询。不保证当前服务支持，须依据实际结果说明。',
    parameters: { type: 'object', properties: properties, required: ['query'], additionalProperties: false } } };
}

export function tutoringProgressTool(): AIToolDefinition {
  const properties: Record<string, AIJsonSchema> = {};
  ['topic', 'foundation', 'currentPoint', 'summary'].forEach((name: string): void => { properties[name] = { type: 'string' }; });
  properties['phase'] = { type: 'string', enum: ['clarifying', 'teaching', 'checking', 'reviewing', 'ended'] };
  ['coveredPoints', 'reviewPoints'].forEach((name: string): void => {
    properties[name] = { type: 'array', items: { type: 'string' } };
  });
  return { type: 'function', function: { name: 'update_learning_progress',
    description: '记录当前教学目标、用户基础、知识点、待巩固点和阶段。每轮回答前更新；不凭一次答对宣称完全掌握。结束时保存简短总结，继续学习时恢复阶段。',
    parameters: { type: 'object', properties: properties,
      required: ['topic', 'foundation', 'currentPoint', 'summary', 'phase', 'coveredPoints', 'reviewPoints'], additionalProperties: false } } };
}


export class TutoringTools implements AgentToolExecutor {
  state: TutoringState;
  changed: boolean = false;
  sources: WebSearchSource[] = [];
  searchNotice: string = '';
  private searches: number = 0;
  private search: ((query: string) => Promise<WebSearchResult>) | undefined;
  constructor(state: TutoringState, search?: (query: string) => Promise<WebSearchResult>) { this.state = state; this.search = search; }
  async execute(name: string, args: string, callId: string): Promise<string> {
    if (name === 'web_search') {
      if (this.search === undefined || this.searches >= 2) return JSON.stringify({ status: 'empty', data: null, message: '本轮搜索不可用或达到两次上限，请继续教学并说明资料限制。', actionId: '' });
      const query: TutoringSearchQuery = JSON.parse(args) as TutoringSearchQuery;
      if (query === null || typeof query !== 'object' || Object.keys(query).length !== 1 || typeof query.query !== 'string' || query.query.trim().length === 0 || query.query.length > 500) throw new Error('搜索参数无效');
      this.searches += 1;
      const result: WebSearchResult = await this.search(query.query);
      if (result.status === 'ok') this.sources = this.sources.concat(result.sources);
      if (result.status !== 'ok' || result.sources.length === 0) this.searchNotice = result.message;

      return JSON.stringify({ status: result.status === 'ok' ? 'ok' : 'empty', data: result.status === 'ok' ? result : null,
        message: result.message, actionId: '' });
    }
    if (name !== 'update_learning_progress' || callId.length === 0) throw new Error('学习工具调用无效');
    try {
      this.state = parseTutoringState(args);
    } catch {

      return JSON.stringify({ status: 'empty', data: null, message: '学习进度未暂存：请按工具结构重新提交全部字段。topic、foundation、currentPoint、summary必须是1000字以内的字符串，未知时使用空字符串；coveredPoints和reviewPoints必须是字符串数组；phase必须使用工具枚举值。', actionId: '' });
    }
    this.changed = true;
    return JSON.stringify({ status: 'ok', data: this.state, message: '本轮进度已暂存，回答保存后生效。', actionId: '' });
  }
}
