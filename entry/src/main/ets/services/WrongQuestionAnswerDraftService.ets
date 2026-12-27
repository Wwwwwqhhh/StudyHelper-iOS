import { WrongQuestionContent } from '../models/WrongQuestionModels';


export class WrongQuestionAnswerDraftService {
  content: WrongQuestionContent = {text:'',images:[]};
  status: string = '';
  private id: string = '';
  private saved: string = JSON.stringify({text:'',images:[]});
  private pending: Promise<boolean>|undefined = undefined;
  private persist: (id: string,content: WrongQuestionContent) => Promise<void>;
  private notify: () => void;
  constructor(persist: (id: string,content: WrongQuestionContent) => Promise<void>,notify: () => void) {
    this.persist=persist;this.notify=notify;
  }
  bind(id: string,content: WrongQuestionContent): void {
    if(this.dirty())throw new Error('回答草稿尚未保存，请先重试');
    this.id=id;this.saved=JSON.stringify(content);this.content=JSON.parse(this.saved) as WrongQuestionContent;this.status='';
  }
  dirty(): boolean {return this.pending!==undefined||JSON.stringify(this.content)!==this.saved;}
  change(content: WrongQuestionContent): void {
    this.content=JSON.parse(JSON.stringify(content)) as WrongQuestionContent;
    if(JSON.stringify(this.content)===this.saved&&!this.pending)return;
    this.status='saving';this.notify();this.flush();
  }
  flush(): Promise<boolean> {
    if(this.pending!==undefined)return this.pending;
    if(!this.id||JSON.stringify(this.content)===this.saved)return Promise.resolve(true);
    this.pending=this.writeLatest();return this.pending;
  }
  private async writeLatest(): Promise<boolean> {
    try{
      while(JSON.stringify(this.content)!==this.saved){
        const value: string=JSON.stringify(this.content);this.status='saving';this.notify();
        await this.persist(this.id,JSON.parse(value) as WrongQuestionContent);this.saved=value;
      }
      this.status='saved';return true;
    }catch{this.status='error';return false;}
    finally{this.pending=undefined;this.notify();}
  }
  acceptSubmission(): void {
    if(this.dirty())throw new Error('回答草稿尚未保存');
    this.content={text:'',images:[]};this.saved=JSON.stringify(this.content);this.status='';
  }
}
