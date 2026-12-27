import bridge from '@arkui-x.bridge';
let channel,registration,pending,sequence=0;
async function ready(){
  if(!channel)channel=bridge.createBridge('StudyHelperWrongQuestions');
  if(!registration)registration=channel.registerMethod({name:'wrongImageResult',method:(id,status,value)=>{
    if(pending?.id!==id)return '';const request=pending;pending=undefined;
    if(status==='error')request.reject(new Error(value));else request.resolve(status==='cancelled'?null:value);return '';
  }}).catch(e=>{registration=undefined;throw e});
  await registration;
}
export async function pickImage(context,camera){
  await ready();if(pending)throw new Error('已有图片选择正在进行');const id=String(++sequence);
  const name=await new Promise((resolve,reject)=>{pending={id,resolve,reject};channel.callMethod('pickWrongImage',id,camera).catch(e=>{
    if(pending?.id===id){pending=undefined;reject(new Error('无法打开相机或相册'))}
  })});
  return name===null?null:'file://'+context.filesDir+'/wrong-question-images/'+name;
}
export async function removeImage(context,path){
  const root='file://'+context.filesDir+'/wrong-question-images/';
  if(!path.startsWith(root)||!/^[A-Za-z0-9._-]+$/.test(path.slice(root.length)))throw new Error('图片不在错题本私有目录');
  await ready();const result=await channel.callMethod('deleteWrongImage',path.slice(root.length));
  if(result!=='ok')throw new Error('图片删除失败，请重试');
}
export async function backgroundApp(){await ready();await channel.callMethod('backgroundApp');}
