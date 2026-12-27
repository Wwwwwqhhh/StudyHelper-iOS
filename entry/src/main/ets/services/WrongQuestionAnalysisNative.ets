import { WrongQuestionInput } from '../models/WrongQuestionModels';
import { AIChatResult } from '../models/AIChatModels';
import { AIConfiguration, AIModelProfile } from '../models/AIConfigModels';
import { aiConfigService } from './AIConfigService';
import { aiCredentialStore } from './AICredentialStore';
import { OpenAIChatService } from './OpenAIChatService';
import { NativeAIHttpTransport } from './AIHttpTransport';
import { ChatAttachment, imageInputRejection } from './ChatAttachment';
import { readWrongTitleImages } from './WrongQuestionTitleNative';
import { wrongQuestionAnalysisMessages } from './WrongQuestionAnalysisService';

export interface WrongQuestionAnalysisTask { generate(question: WrongQuestionInput): Promise<string>; cancel(): void; }

export function createWrongQuestionAnalysisTask(): WrongQuestionAnalysisTask {
  const config = aiConfigService.getResult();
  const profile = aiConfigService.getActiveProfile();


  if (config.status !== 'configured' || config.config === undefined || profile === undefined || !aiCredentialStore.getKey(profile.credentialId)?.trim()) throw new Error('请先在学伴设置中配置模型连接');
  return new NativeWrongQuestionAnalysisTask(config.config,profile);
}

class NativeWrongQuestionAnalysisTask implements WrongQuestionAnalysisTask {
  private configuration: AIConfiguration;
  private profile: AIModelProfile;
  private version: number;
  private service: OpenAIChatService = new OpenAIChatService(new NativeAIHttpTransport(),aiCredentialStore);
  private cancelled: boolean = false;
  constructor(configuration: AIConfiguration,profile: AIModelProfile) {
    this.configuration=configuration;this.profile=profile;this.version=aiConfigService.getVersion();
  }
  cancel(): void {this.cancelled=true;this.service.cancel();}
  async generate(question: WrongQuestionInput): Promise<string> {
      let images: ChatAttachment[] | undefined;


      if(question.content.images.length) {
        const rejection: string = imageInputRejection(this.profile);


        if(rejection)throw new Error(rejection);
        images = await readWrongTitleImages({title:question.title,content:question.content},(): boolean=>this.cancelled);


        if(!images||images.length!==question.content.images.length)throw new Error('题目图片读取失败，未生成答案');
      }


      if(this.cancelled)throw new Error('答案生成已取消');
      const result: AIChatResult = await this.service.complete(this.configuration,wrongQuestionAnalysisMessages(question),[],3000,'',undefined,images);


      if(this.cancelled||this.version!==aiConfigService.getVersion())throw new Error('答案生成已取消或模型设置已变化，请重试');


      if(result.status!=='success'||!result.text.trim())throw new Error(result.text||'答案生成失败，请重试');


      if(result.text.includes('（回答达到长度上限，可继续追问。）'))throw new Error('答案未完整生成，请重试，或进入专项学习分步讲解');
      return result.text;
  }
}


export async function generateWrongQuestionAnswer(input: WrongQuestionInput,isCancelled?: () => boolean): Promise<string> {


  if(isCancelled?.())throw new Error('答案生成已取消');
  const task: WrongQuestionAnalysisTask=createWrongQuestionAnalysisTask();
  let timer: number=-1;
  try {


    if(isCancelled===undefined)return await task.generate(input);
    const cancelled: Promise<string>=new Promise<string>((resolve: (value: string) => void,reject: (reason: Error) => void): void=>{
      timer=setInterval(()=>{if(isCancelled()){task.cancel();reject(new Error('答案生成已取消'));}},50);
    });
    return await Promise.race([task.generate(input),cancelled]);
  } finally {if(timer!==-1)clearInterval(timer);task.cancel();}
}
