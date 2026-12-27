import { WrongQuestion } from '../models/WrongQuestionModels';
import { NativeAgentGraph, NativeAgentPorts } from '../agent/NativeAgentEnvironment';

export interface WrongReviewStorePort {
  listQuestions(folderId: number): Promise<WrongQuestion[]>;
  readQuestion(id: string): Promise<WrongQuestion | undefined>;
}
export interface WrongReviewModelPort {
  complete(messages: string, tools: string, forcedTool?: string): Promise<string>;
  cancel(): void;
}
interface WrongReviewArguments { offset?: number; limit?: number; id?: string; ids?: string[]; reason?: string; }
interface WrongReviewOutcome { status: string; ids: string[]; reason: string; error: string; }
interface WrongReviewCandidate {
  id: string; title: string; summary: string; imageCount: number;
  review: Object; lastAnsweredAt: number | null; lastWrongAt: number | null;
}
interface WrongReviewRequest { count: number; total: number; }
interface WrongReviewStats { total: number; requested: number; now: number; dueCount: number; wrongCount: number; allIds?: string[]; }
interface WrongReviewPage { total: number; offset: number; items: WrongReviewCandidate[]; }
interface WrongReviewReadContent { text: string; imageCount: number; }
interface WrongReviewDetail { candidate: WrongReviewCandidate; content: WrongReviewReadContent; imageNotice: string; }
interface WrongReviewPlan { ids: string[]; reason: string; }
interface WrongReviewReply<T> { status: string; data: T; }
interface WrongReviewErrorReply { status: string; message: string; }

// Pure business boundary. Tools only expose a frozen current-folder snapshot;
// final validation rereads storage so deleted/moved/changed records cannot enter a plan.
export class WrongQuestionReviewAgentService implements NativeAgentPorts {
  private store: WrongReviewStorePort;
  private model: WrongReviewModelPort;
  private loader: () => Promise<NativeAgentGraph>;
  private cancelled: boolean = false;
  private started: boolean = false;
  private folderId: number = 0;
  private count: number = 0;
  private snapshot: WrongQuestion[] = [];
  private fingerprint: string = '';
  private selected: string[] = [];
  constructor(store: WrongReviewStorePort, model: WrongReviewModelPort, loader: () => Promise<NativeAgentGraph>) {
    this.store=store;this.model=model;this.loader=loader;
  }
  cancel(): void { this.cancelled=true;this.model.cancel(); }
  isCancelled(): boolean { return this.cancelled; }
  private check(): void { if(this.cancelled)throw new Error('回顾计划已取消'); }
  complete(messages: string, tools: string, forcedTool?: string): Promise<string> {
    this.check();return this.model.complete(messages,tools,forcedTool);
  }
  private candidate(q: WrongQuestion): WrongReviewCandidate {
    return {id:q.id,title:q.title,summary:q.content.text.slice(0,500),imageCount:q.content.images.length,
      review:q.review,lastAnsweredAt:q.lastAnsweredAt,lastWrongAt:q.lastWrongAt};
  }
  private async validate(ids: string[]): Promise<void> {
    this.check();


    if(!Array.isArray(ids)||ids.length!==this.count||ids.some((id: string): boolean => typeof id!=='string')||
      ids.some((id: string,index: number): boolean=>ids.indexOf(id)!==index)||ids.some((id: string): boolean => !this.snapshot.some((q: WrongQuestion): boolean => q.id===id)))throw new Error('回顾计划数量、归属或唯一性校验失败');
    const latest: WrongQuestion[]=(await this.store.listQuestions(this.folderId)).filter((q: WrongQuestion): boolean => q.folderId===this.folderId);
    this.check();if(JSON.stringify(latest)!==this.fingerprint)throw new Error('错题数据已变化，请重新生成回顾计划');
    for(const id of ids){const q: WrongQuestion | undefined=await this.store.readQuestion(id);this.check();if(!q||q.folderId!==this.folderId)throw new Error('回顾题目已删除或移出当前夹');}
  }
  async plan(folderId: number,count: number): Promise<string[]> {


    if(this.started)throw new Error('本次回顾任务已启动');this.started=true;this.check();


    if(!Number.isInteger(folderId)||folderId<1||!Number.isInteger(count)||count<1)throw new Error('回顾题量无效');
    this.folderId=folderId;this.count=count;
    this.snapshot=JSON.parse(JSON.stringify((await this.store.listQuestions(folderId)).filter((q: WrongQuestion): boolean => q.folderId===folderId))) as WrongQuestion[];
    this.check();if(count>this.snapshot.length)throw new Error('回顾题量超出当前夹题量');
    this.fingerprint=JSON.stringify(this.snapshot);
    const graph: NativeAgentGraph=await this.loader();this.check();
    const request: WrongReviewRequest={count:count,total:this.snapshot.length};
    const result: WrongReviewOutcome=JSON.parse(await graph.runWrongQuestionReviewGraph(JSON.stringify(request),this)) as WrongReviewOutcome;
    this.check();if(result.status!=='completed'||this.selected.length===0)throw new Error(result.error||'Agent未提交回顾计划');
    await this.validate(result.ids);return result.ids.slice();
  }
  async execute(name: string, raw: string, callId: string): Promise<string> {
    try{
      this.check();if(!this.started||!callId||raw.length>1000000)throw new Error('无效回顾工具任务');
      const args: WrongReviewArguments=JSON.parse(raw) as WrongReviewArguments;


      if(!args||typeof args!=='object'||Array.isArray(args))throw new Error('工具参数格式无效');
      const allowed: string[]=name==='query_wrong_review_stats'?[]:name==='list_wrong_review_candidates'?['offset','limit']:name==='read_wrong_review_question'?['id']:name==='save_wrong_review_plan'?['ids','reason']:['__unknown'];


      if(allowed[0]==='__unknown'||Object.keys(args).some((key: string): boolean => !allowed.includes(key)))throw new Error('未开放的工具或参数');


      if(name==='query_wrong_review_stats'){
        const data: WrongReviewStats={total:this.snapshot.length,requested:this.count,now:Date.now(),dueCount:this.snapshot.filter((q: WrongQuestion): boolean=>q.review.dueAt<=Date.now()).length,wrongCount:this.snapshot.reduce((total: number,q: WrongQuestion): number=>total+q.review.wrongCount,0),allIds:this.count===this.snapshot.length?this.snapshot.map((q: WrongQuestion): string=>q.id):undefined};
        const reply: WrongReviewReply<WrongReviewStats>={status:'ok',data:data};return JSON.stringify(reply);
      }


      if(name==='list_wrong_review_candidates'){


        if(args.offset===undefined||!Number.isInteger(args.offset)||args.offset<0||args.limit===undefined||!Number.isInteger(args.limit)||args.limit<1||args.limit>50)throw new Error('候选分页参数无效');
        const data: WrongReviewPage={total:this.snapshot.length,offset:args.offset,items:this.snapshot.slice(args.offset,args.offset+args.limit).map((q: WrongQuestion): WrongReviewCandidate=>this.candidate(q))};
        const reply: WrongReviewReply<WrongReviewPage>={status:'ok',data:data};return JSON.stringify(reply);
      }


      if(name==='read_wrong_review_question'){
        const q: WrongQuestion | undefined=this.snapshot.find((q: WrongQuestion): boolean=>q.id===args.id);


        if(!q)throw new Error('题目不属于当前错题夹');
        const content: WrongReviewReadContent={text:q.content.text.slice(0,12000),imageCount:q.content.images.length};
        const data: WrongReviewDetail={candidate:this.candidate(q),content:content,imageNotice:q.content.images.length?'仅依据可用题干、标题及复习记录，未识别图片内容':''};
        const reply: WrongReviewReply<WrongReviewDetail>={status:'ok',data:data};return JSON.stringify(reply);
      }


      if(!Array.isArray(args.ids)||typeof args.reason!=='string'||!args.reason.trim()||args.reason.length>1000)throw new Error('回顾计划缺少题目或依据');
      await this.validate(args.ids);this.selected=args.ids.slice();
      const data: WrongReviewPlan={ids:this.selected,reason:args.reason.trim()};
      const reply: WrongReviewReply<WrongReviewPlan>={status:'ok',data:data};return JSON.stringify(reply);
    }catch(error){const reply: WrongReviewErrorReply={status:'error',message:error instanceof Error?error.message:'回顾工具执行失败'};return JSON.stringify(reply);}
  }
}
