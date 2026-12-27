import { SpeechDependencies, SpeechEvent, SpeechSystemSession } from '../models/SpeechModels';
import { SPEECH_MAX_PCM_BYTES } from './SpeechProtocol';

export interface StreamingSpeechResult { text: string; error: string; }

// A single logical utterance owns its local decoder. Audio continues arriving
// while the native model processes the previous block. Neither finalization
// nor cancellation of one utterance can close another utterance's decoder.
export class StreamingSpeechUtterance {
  private deps: SpeechDependencies;
  private hotwords: string[];
  private changed: () => void;
  private system: SpeechSystemSession | undefined = undefined;
  private chain: Promise<void> = Promise.resolve();
  private pending: ArrayBuffer[] = [];
  private bytes: number = 0;
  private partBytes: number = 0;
  private committed: string = '';
  private partial: string = '';
  private finalText: string = '';
  private finalReceived: boolean = false;
  private error: string = '';
  private cancelled: boolean = false;
  private ending: boolean = false;
  constructor(deps: SpeechDependencies, hotwords: string[], changed: () => void) {
    this.deps=deps;this.hotwords=hotwords;this.changed=changed;
  }
  text(): string { return (this.committed+' '+this.partial).trim(); }
  append(buffer: ArrayBuffer): void {
    if(this.cancelled||this.ending||this.error)return;
    this.pending.push(buffer);this.bytes+=buffer.byteLength;
    // 200 ms blocks match the existing Paraformer batching policy.
    if(this.bytes>=6400)this.flush();
  }
  private flush(): void {
    if(this.bytes===0)return;
    const pieces:ArrayBuffer[]=this.pending;const bytes:Uint8Array=new Uint8Array(this.bytes);
    let offset:number=0;for(const piece of pieces){bytes.set(new Uint8Array(piece),offset);offset+=piece.byteLength;}
    this.pending=[];this.bytes=0;
    this.chain=this.chain.then(async()=>{if(!this.cancelled&&!this.error)await this.feed(bytes);}).catch((error:Error)=>{
      if(!this.cancelled){this.error=error.message||'本地实时识别失败';this.changed();}
    });
  }
  private async open():Promise<SpeechSystemSession|undefined> {
    if(this.system!==undefined)return this.system;
    const session:SpeechSystemSession=await this.deps.system();
    if(this.cancelled){session.cancel();return undefined;}
    this.system=session;this.finalReceived=false;this.finalText='';
    await session.start('voice'+Date.now().toString(),(event:SpeechEvent)=>{
      if(this.cancelled||this.system!==session)return;
      if(event.state==='error'){this.error=event.text||'本地实时识别失败';this.changed();return;}
      if(event.state==='result'){this.finalReceived=true;this.finalText=event.text;}
      if(event.state==='partial'||event.state==='result'){
        if(this.partial!==event.text){this.partial=event.text;this.changed();}
      }
    },false,this.hotwords);
    if(this.cancelled){session.cancel();return undefined;}
    return session;
  }
  private async feed(bytes:Uint8Array):Promise<void> {
    for(let offset=0;offset<bytes.length;){
      if(this.cancelled||this.error)return;
      const session:SpeechSystemSession|undefined=await this.open();if(session===undefined)return;
      const count:number=Math.min(bytes.length-offset,SPEECH_MAX_PCM_BYTES-this.partBytes);
      const block:Uint8Array=bytes.slice(offset,offset+count);
      if(session.writeBuffered!==undefined)await session.writeBuffered(block);else session.write(block);
      this.partBytes+=count;offset+=count;
      if(this.partBytes>=SPEECH_MAX_PCM_BYTES)await this.finishPart();
    }
  }
  private async finishPart():Promise<void> {
    const session:SpeechSystemSession|undefined=this.system;if(session===undefined)return;
    try {
      await session.finish();
      if(this.cancelled)return;
      if(this.error)throw new Error(this.error);
      if(!this.finalReceived)throw new Error('本地识别未返回最终文字');
      this.committed=(this.committed+' '+this.finalText).trim();this.partial='';this.partBytes=0;this.changed();
    }finally{session.cancel();if(this.system===session)this.system=undefined;}
  }
  async finish():Promise<StreamingSpeechResult> {
    this.ending=true;this.flush();
    try {
      await this.chain;
      if(!this.cancelled&&!this.error)await this.finishPart();
      return {text:this.cancelled?'':this.committed,error:this.error};
    }catch(error){return {text:'',error:(error as Error).message||'本地识别失败'};}
    finally{this.cancel();}
  }
  cancel():void {
    this.cancelled=true;this.pending=[];this.bytes=0;
    this.system?.cancel();this.system=undefined;
  }
}
