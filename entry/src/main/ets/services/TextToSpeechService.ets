import { common } from '@kit.AbilityKit';
import { tutoringReplyBody } from './ExistingConnectionWebSearch';
import { knowledgeReplyBody } from './KnowledgeCitations';
import { limitVoiceReply } from './VoiceReply';

export interface SpeechOutputBackend {
  prepare(): Promise<void>;
  speak(text: string, rate: number): Promise<string>;
  stop(): Promise<void>;
  dispose(): Promise<void>;
}
export interface SpeechOutputOptions { language?: string; rate?: number; }
export const VOICE_CHAT_RATE: number = 1.25;
export interface SpeechOutputResult { status: 'completed' | 'cancelled' | 'failed'; message?: string; }

export function speechReplyText(text: string): string {
  const body: string = knowledgeReplyBody(tutoringReplyBody(text))
    .replace(/```[\s\S]*?```/g, ' 代码见屏幕。 ')
    .replace(/\\\[[\s\S]*?\\\]|\$\$[\s\S]*?\$\$/g, ' 公式见屏幕。 ')
    .replace(/!\[[^\]]*\]\([^)]*\)/g, ' 图片见屏幕。 ')
    .replace(/\[(?:K\d+|\d+)\]\([^)]*\)/g, '')
    .replace(/\[([^\]]+)\]\([^)]*\)/g, '$1')
    .replace(/https?:\/\/[^\s]+/g, '')
    .replace(/[*_`#~|]/g, '').trim();
  return limitVoiceReply(body);
}
export class TextToSpeechService {
  private backend: SpeechOutputBackend | undefined = undefined;
  private loading: Promise<SpeechOutputBackend> | undefined = undefined;
  private generation: number = 0;
  private teardown: Promise<void> = Promise.resolve();
  private async load(context?: common.Context): Promise<SpeechOutputBackend> {
    if (this.backend !== undefined) return this.backend;
    if (this.loading === undefined) {
      this.loading = (async (): Promise<SpeechOutputBackend> => {
        if (!context) throw new Error('语音服务尚未初始化');
        const module = await import('./LocalNarrationOutput');
        return new module.LocalNarrationOutput(context);
      })();
    }
    try { this.backend = await this.loading; return this.backend; }
    finally { this.loading = undefined; }
  }
  async prepare(context?: common.Context): Promise<boolean> {
    const token:number=this.generation;
    try{
      await this.teardown;if(token!==this.generation)return false;
      const backend=await this.load(context);if(token!==this.generation)return false;
      await backend.prepare();return token===this.generation;
    }catch{return false;}
  }
  async speak(text: string, options?: SpeechOutputOptions, context?: common.Context): Promise<SpeechOutputResult> {
    if(options?.language!==undefined&&options.language!=='zh-CN')return {status:'failed',message:'当前语音接口支持中文及中英混排'};
    const token: number = ++this.generation;
    try {
      await this.teardown;
      if(token!==this.generation)return {status:'cancelled'};
      const backend = await this.load(context);
      if (token !== this.generation) return {status:'cancelled'};
      await backend.stop();
      if(token!==this.generation)return {status:'cancelled'};
      await backend.prepare();
      if (token !== this.generation) return {status:'cancelled'};
      // Synthesize one bounded section at a time so cancellation does not enqueue the rest of the reply.
      const rate: number = Math.max(0.5, Math.min(2, options?.rate ?? 1));
      for (let offset=0; offset<text.length; offset+=500) {
        if (token !== this.generation) return {status:'cancelled'};
        const part: string = text.slice(offset,offset+500).trim();
        if (part && await backend.speak(part, rate) !== 'completed') return {status:'cancelled'};
      }
      return {status:token===this.generation?'completed':'cancelled'};
    } catch (error) {
      if (token !== this.generation) return {status:'cancelled'};
      return {status:'failed',message:(error as Error).message};
    }
  }
  async stop(): Promise<void> {
    this.generation++;
    // Serializing cleanup ensures rapid exit/re-entry cannot stop a new request.
    const task:Promise<void>=this.teardown.then(async()=>{try{await this.backend?.stop();}catch{}});
    this.teardown=task;await task;
  }
  async dispose(): Promise<void> {
    this.generation++;
    const task:Promise<void>=this.teardown.then(async()=>{
      try{
        const backend=this.backend??await this.loading;
        if (backend !== undefined) await backend.dispose();
      }catch{}
      this.backend=undefined;
    });
    this.teardown=task;await task;
  }
}
