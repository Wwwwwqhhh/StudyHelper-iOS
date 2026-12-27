import bridge from '@arkui-x.bridge';
import util from '@ohos.util';

let channel, ready, sequence = 0, stream, listener, failure, visibilityListener, visibilityRevision=0, visibilityRegistration=0;
const operations = new Map();
async function prepareBridge() {
  if (!channel) channel = bridge.createBridge('StudyHelperVoiceChat');
  if (!ready) ready = Promise.all([
    channel.registerMethod({name:'voiceResponse',method:(id,ok,value)=>{
      const op=operations.get(id);
      if(op){operations.delete(id);clearTimeout(op.timer);ok?op.resolve(value):op.reject(Error(value));}
      return '';
    }}),
    channel.registerMethod({name:'voicePcm',method:(id,value)=>{
      if(id===stream&&listener){const bytes=new util.Base64Helper().decodeSync(value);listener(bytes.buffer.slice(bytes.byteOffset,bytes.byteOffset+bytes.byteLength));}
      return '';
    }}),
    channel.registerMethod({name:'voiceCaptureError',method:(id,message)=>{if(id===stream)failure?.(message);return '';}}),
    channel.registerMethod({name:'voiceVisibility',method:(visible)=>{visibilityRevision++;visibilityListener?.(visible===true||visible==='true');return '';}})
  ]).catch(error=>{ready=undefined;throw error;});
  await ready;
}
async function call(method,...args){
  await prepareBridge();const id='voice'+(++sequence);
  return new Promise((resolve,reject)=>{
    const timer=setTimeout(()=>{operations.delete(id);reject(Error('语音服务响应超时'));},method==='speak'?180000:15000);
    operations.set(id,{resolve,reject,timer});
    channel.callMethod(method,id,...args).catch(error=>{clearTimeout(timer);operations.delete(id);reject(error);});
  });
}
export async function registerVoiceVisibility(callback){
 const registration=++visibilityRegistration;await prepareBridge();
 if(registration!==visibilityRegistration)return ()=>{};
 visibilityListener=callback;
 const revision=visibilityRevision;
 try{const visible=await call('voiceVisibilityState');if(visibilityListener===callback&&revision===visibilityRevision)callback(visible==='true');}
 catch{/* Ability lifecycle remains the primary signal if the native query fails. */}
 return ()=>{if(visibilityListener===callback){visibilityListener=undefined;visibilityRegistration++;}};
}
export function createCapture(){
 let ownId;
 return {
  async start(callback,onError){ownId='capture'+(++sequence);stream=ownId;listener=callback;failure=onError;
   const id=ownId;
   try{await call('startCapture',id);if(stream!==id)await call('stopCapture',id);}catch(error){if(stream===id){stream=undefined;listener=undefined;failure=undefined;}throw error;}
  },
  async stop(){const id=ownId;if(!id)return;if(stream===id){stream=undefined;listener=undefined;failure=undefined;}await call('stopCapture',id);}
 };
}
export const speechOutput = {
  play(path, mediaVolume = false) { return call(mediaVolume ? 'playSpeechMedia' : 'playSpeech', path); },
  async stop() { await call('stopSpeech'); }
};
