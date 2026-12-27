import { WrongQuestionInput } from '../models/WrongQuestionModels';
import { ChatAttachment } from './ChatAttachment';
import { NativeAgentGraph, NativeAgentPorts } from '../agent/NativeAgentEnvironment';

export interface WrongTitleModelPort {
  complete(messages: string, tools: string, forcedTool?: string, attachment?: ChatAttachment, imageAttachments?: ChatAttachment[]): Promise<string>;
  cancel(): void;
}
interface WrongTitleItem { sourceKey: string; text: string; imageCount: number; imageReady: boolean; }
interface WrongTitleMapping { sourceKey: string; title: string; }
interface WrongTitleOutcome { titles: WrongTitleMapping[]; cancelled: boolean; }

export class WrongQuestionTitleAgentService implements NativeAgentPorts {
  private model: WrongTitleModelPort;
  private loader: () => Promise<NativeAgentGraph>;
  private reader: (item: WrongQuestionInput) => Promise<ChatAttachment[] | undefined>;
  private attachments: Map<string,ChatAttachment[]> = new Map<string,ChatAttachment[]>();
  private cancelled: boolean = false;
  private started: boolean = false;
  private externalCancelled: () => boolean;
  constructor(model: WrongTitleModelPort, loader: () => Promise<NativeAgentGraph>, reader: (item: WrongQuestionInput) => Promise<ChatAttachment[] | undefined>, isCancelled: () => boolean = (): boolean => false) {
    this.model=model;this.loader=loader;this.reader=reader;this.externalCancelled=isCancelled;
  }
  cancel(): void { this.cancelled=true;this.model.cancel();this.attachments.clear(); }
  isCancelled(): boolean { return this.cancelled||this.externalCancelled(); }
  complete(messages: string, tools: string, forcedTool?: string, attachmentKey?: string): Promise<string> {


    if(this.isCancelled())return Promise.reject(new Error('标题生成已取消'));
    return this.model.complete(messages,tools,forcedTool,undefined,attachmentKey?this.attachments.get(attachmentKey):undefined);
  }
  execute(_name: string,_args: string,_callId: string): Promise<string> { return Promise.reject(new Error('标题图未开放业务工具')); }
  async generate(inputs: WrongQuestionInput[]): Promise<WrongQuestionInput[]> {


    if(this.started)throw new Error('标题生成任务已启动');this.started=true;
    const items: WrongQuestionInput[]=JSON.parse(JSON.stringify(inputs)) as WrongQuestionInput[];
    const candidates: WrongTitleItem[]=[];const seen: Set<string>=new Set<string>();
    try{
      for(const item of items){


        if(this.isCancelled())break;


        if(!item.sourceKey||seen.has(item.sourceKey))continue;
        seen.add(item.sourceKey);
        // Duplicate source keys are ambiguous and must keep every fallback.


        if(items.filter((other: WrongQuestionInput): boolean=>other.sourceKey===item.sourceKey).length!==1)continue;


        if(item.content.images.length){
          try{const attachment: ChatAttachment[] | undefined=await this.reader(item);if(attachment&&attachment.length===item.content.images.length&&!this.isCancelled())this.attachments.set(item.sourceKey,attachment);}catch{/* Unreadable or unsupported images retain fallback. */}
        }
        candidates.push({sourceKey:item.sourceKey,text:item.content.text,imageCount:item.content.images.length,imageReady:this.attachments.has(item.sourceKey)});
      }


      if(this.isCancelled())return items;
      const graph: NativeAgentGraph=await this.loader();
      const result: WrongTitleOutcome=JSON.parse(await graph.runWrongQuestionTitleGraph(JSON.stringify({items:candidates}),this)) as WrongTitleOutcome;


      if(this.isCancelled()||result.cancelled||!Array.isArray(result.titles))return items;
      for(const mapping of result.titles){
        const matches: WrongQuestionInput[]=items.filter((item: WrongQuestionInput): boolean=>item.sourceKey===mapping.sourceKey);


        if(matches.length===1&&typeof mapping.title==='string'&&mapping.title.trim()&&result.titles.filter((other: WrongTitleMapping): boolean=>other.sourceKey===mapping.sourceKey).length===1){matches[0].title=mapping.title.trim();matches[0].titlePending=false;}
      }
      return items;
    }catch{return items;}finally{this.attachments.clear();}
  }
}
