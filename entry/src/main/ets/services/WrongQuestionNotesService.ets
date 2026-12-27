
export class WrongQuestionNotesService {
  text: string = '';
  status: string = '';
  private id: string = '';
  private saved: string = '';
  private timer: number = -1;
  private pending: Promise<boolean>|undefined = undefined;
  private persist: (id: string,text: string) => Promise<void>;
  private notify: () => void;
  private delay: number;
  constructor(persist: (id: string,text: string) => Promise<void>,notify: () => void,delay: number=500) {
    this.persist=persist;this.notify=notify;this.delay=delay;
  }
  bind(id: string,text: string): void {
    this.cancelTimer();this.id=id;this.text=text;this.saved=text;this.status='';
  }
  private cancelTimer(): void {if(this.timer!==-1){clearTimeout(this.timer);this.timer=-1;}}
  dirty(): boolean {return this.text!==this.saved||this.pending!==undefined;}
  change(text: string): void {
    this.text=text;this.cancelTimer();this.status=this.text===this.saved?'saved':'pending';this.notify();
    if(this.text!==this.saved)this.timer=setTimeout(()=>{this.timer=-1;this.flush();},this.delay);
  }
  flush(): Promise<boolean> {
    this.cancelTimer();
    if(this.pending!==undefined)return this.pending;
    if(!this.id||this.text===this.saved)return Promise.resolve(true);
    this.pending=this.writeLatest();return this.pending;
  }
  private async writeLatest(): Promise<boolean> {
    try {
      while(this.text!==this.saved){
        const text: string=this.text;this.status='saving';this.notify();
        await this.persist(this.id,text);this.saved=text;
      }
      this.cancelTimer();this.status='saved';return true;
    } catch {this.cancelTimer();this.status='error';return false;}
    finally {this.pending=undefined;this.notify();}
  }
}
