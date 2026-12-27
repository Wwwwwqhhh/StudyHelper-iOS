import { WrongQuestionStore } from './WrongQuestionStore';
import { WrongQuestionReviewAgentService, WrongReviewStorePort, WrongReviewModelPort } from './WrongQuestionReviewAgentService';
import { WrongQuestion } from '../models/WrongQuestionModels';
import { AgentModelBridge } from '../agent/AgentModelBridge';
import { loadAgentGraph } from '../agent/NativeAgentEnvironment';
import { aiConfigService } from './AIConfigService';
import { aiCredentialStore } from './AICredentialStore';
import { OpenAIChatService } from './OpenAIChatService';
import { NativeAIHttpTransport } from './AIHttpTransport';

const reviews: Map<WrongQuestionStore,WrongQuestionReviewAgentService>=new Map<WrongQuestionStore,WrongQuestionReviewAgentService>();

class NativeWrongReviewStore implements WrongReviewStorePort {
  private store: WrongQuestionStore;
  constructor(store: WrongQuestionStore){this.store=store;}
  listQuestions(folderId: number): Promise<WrongQuestion[]> { return this.store.listQuestions(folderId); }
  readQuestion(id: string): Promise<WrongQuestion | undefined> { return this.store.readQuestion(id); }
}
class NativeWrongReviewModel implements WrongReviewModelPort {
  private bridge: AgentModelBridge;
  constructor(bridge: AgentModelBridge){this.bridge=bridge;}
  complete(messages: string,tools: string,forcedTool?: string): Promise<string> { return this.bridge.complete(messages,tools,forcedTool); }
  cancel(): void { this.bridge.cancel(); }
}

// Returns a task-owned cancellation closure for UI lifecycles. A stale closure
// cannot cancel a newer task using the same store.
export interface WrongQuestionReviewTask { plan(folderId: number,count: number): Promise<string[]>; cancel(): void; }
export function createWrongQuestionReviewTask(store: WrongQuestionStore): WrongQuestionReviewTask {
  const config=aiConfigService.getResult();const profile=aiConfigService.getActiveProfile();
  if(config.status!=='configured'||config.config===undefined||!profile?.supportsToolCalling||!aiCredentialStore.getKey(profile.credentialId)?.trim())throw new Error('请先配置支持工具调用的学伴模型和API Key');
  const version: number=aiConfigService.getVersion();
  const model: AgentModelBridge=new AgentModelBridge(new OpenAIChatService(new NativeAIHttpTransport(),aiCredentialStore),config.config);
  const task: WrongQuestionReviewAgentService=new WrongQuestionReviewAgentService(new NativeWrongReviewStore(store),new NativeWrongReviewModel(model),loadAgentGraph);
  return new NativeWrongReviewTask(store,task,version);
}
class NativeWrongReviewTask implements WrongQuestionReviewTask {
  private store: WrongQuestionStore;
  private service: WrongQuestionReviewAgentService;
  private version: number;
  constructor(store: WrongQuestionStore,service: WrongQuestionReviewAgentService,version: number){this.store=store;this.service=service;this.version=version;}
  cancel(): void { this.service.cancel();if(reviews.get(this.store)===this.service)reviews.delete(this.store); }
  async plan(folderId: number,count: number): Promise<string[]> {
    reviews.get(this.store)?.cancel();reviews.set(this.store,this.service);
    try{const ids: string[]=await this.service.plan(folderId,count);
      if(aiConfigService.getVersion()!==this.version)throw new Error('AI配置已变化，请重新生成回顾计划');return ids;
    }finally{if(reviews.get(this.store)===this.service)reviews.delete(this.store);}
  }
}
export function planWrongQuestionReview(store: WrongQuestionStore,folderId: number,count: number): Promise<string[]> {
  try{return createWrongQuestionReviewTask(store).plan(folderId,count);}catch(error){return Promise.reject(error);}
}
export function cancelWrongQuestionReview(store?: WrongQuestionStore): void {
  if(store){reviews.get(store)?.cancel();reviews.delete(store);}
  else{reviews.forEach((task: WrongQuestionReviewAgentService): void=>task.cancel());reviews.clear();}
}
