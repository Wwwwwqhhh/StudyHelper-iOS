import fs from '@ohos.file.fs';
import util from '@ohos.util';
import { WrongQuestionInput } from '../models/WrongQuestionModels';
import { WrongQuestionTitleAgentService, WrongTitleModelPort } from './WrongQuestionTitleAgentService';
import { ChatAttachment, imageInputRejection } from './ChatAttachment';
import { AgentModelBridge } from '../agent/AgentModelBridge';
import { loadAgentGraph } from '../agent/NativeAgentEnvironment';
import { aiConfigService } from './AIConfigService';
import { aiCredentialStore } from './AICredentialStore';
import { OpenAIChatService } from './OpenAIChatService';
import { NativeAIHttpTransport } from './AIHttpTransport';
import { currentPlatform } from './CurrentPlatform';

class NativeWrongTitleModel implements WrongTitleModelPort {
  private bridge: AgentModelBridge;
  constructor(bridge: AgentModelBridge){this.bridge=bridge;}
  complete(messages: string,tools: string,forcedTool?: string,attachment?: ChatAttachment,imageAttachments?: ChatAttachment[]): Promise<string> {
    return this.bridge.complete(messages,tools,forcedTool,attachment,imageAttachments);
  }
  cancel(): void { this.bridge.cancel(); }
}

// A separate service/transport per task avoids cancelling chat or another import.
export async function generateWrongQuestionTitles(items: WrongQuestionInput[], isCancelled: () => boolean = (): boolean => false): Promise<WrongQuestionInput[]> {
  if(isCancelled())return items;
  const config=aiConfigService.getResult();const profile=aiConfigService.getActiveProfile();
  if(config.status!=='configured'||config.config===undefined||profile===undefined||!aiCredentialStore.getKey(profile.credentialId)?.trim())return items;
  const canReadImages: boolean=imageInputRejection(profile)==='';
  const version: number=aiConfigService.getVersion();
  const service: WrongQuestionTitleAgentService=new WrongQuestionTitleAgentService(
    new NativeWrongTitleModel(new AgentModelBridge(new OpenAIChatService(new NativeAIHttpTransport(),aiCredentialStore),config.config,2048)),loadAgentGraph,
    (item: WrongQuestionInput): Promise<ChatAttachment[] | undefined>=>canReadImages?readWrongTitleImages(item,isCancelled):Promise.resolve(undefined),isCancelled);
  const result: WrongQuestionInput[]=await service.generate(items);
  return aiConfigService.getVersion()===version?result:items;
}
export async function readWrongTitleImages(item: WrongQuestionInput, isCancelled: () => boolean): Promise<ChatAttachment[] | undefined> {
  const images: ChatAttachment[]=[];
  for(const uri of item.content.images){if(isCancelled())return undefined;const image: ChatAttachment | undefined=await readWrongTitleImage(uri);if(isCancelled()||!image)return undefined;images.push(image);}
  return images;
}
async function readWrongTitleImage(uri: string): Promise<ChatAttachment | undefined> {
  if(!uri.startsWith('file://'))return undefined;
  const platform = currentPlatform();
  if (platform === 'ios') {

    const ios = await import('./IOSQuestionImage');
    return await ios.prepareIOSQuestionImage(uri);
  }
  if (platform !== 'android' && platform !== 'harmony') return undefined;
  const path: string=uri.slice(7);const file: fs.File=await fs.open(path,fs.OpenMode.READ_ONLY);
  try{
    const stat: fs.Stat=await fs.stat(file.fd);if(stat.size<=0||stat.size>8*1024*1024)return undefined;
    const buffer: ArrayBuffer=new ArrayBuffer(stat.size);let offset: number=0;
    while(offset<stat.size){const part: ArrayBuffer=new ArrayBuffer(stat.size-offset);const read: number=await fs.read(file.fd,part);if(read<=0)return undefined;new Uint8Array(buffer).set(new Uint8Array(part,0,read),offset);offset+=read;}
    const bytes: Uint8Array=new Uint8Array(buffer);let mime: string='';
    if(bytes[0]===0xff&&bytes[1]===0xd8)mime='image/jpeg';
    else if(bytes[0]===0x89&&bytes[1]===0x50&&bytes[2]===0x4e&&bytes[3]===0x47)mime='image/png';
    else if(bytes[0]===0x47&&bytes[1]===0x49&&bytes[2]===0x46)mime='image/gif';
    else if(bytes[0]===0x52&&bytes[1]===0x49&&bytes[8]===0x57&&bytes[9]===0x45)mime='image/webp';
    if(!mime)return undefined;
    return {name:'question-image',text:'',mime:mime,base64:new util.Base64Helper().encodeToStringSync(bytes)};
  }finally{await fs.close(file);}
}
