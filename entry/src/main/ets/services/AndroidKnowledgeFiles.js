import bridge from '@arkui-x.bridge';
let channel, registration, pending, sequence=0;
export async function pickFiles(){


  if(!channel)channel=bridge.createBridge('StudyHelperKnowledgeFiles');


  if(!registration)registration=channel.registerMethod({name:'knowledgeFilesResult',method:(id,status,payload)=>{


    if(pending?.id!==id)return '';
    const current=pending;pending=undefined;


    if(status==='error')current.reject(new Error(payload));
    else {try{current.resolve(status==='cancelled'?[]:JSON.parse(payload));}catch(error){current.reject(error);}}
    return '';
  }}).catch(error=>{registration=undefined;throw error;});
  await registration;if(pending)throw new Error('已有资料选择正在进行');
  const id=String(++sequence);
  return new Promise((resolve,reject)=>{pending={id,resolve,reject};channel.callMethod('openKnowledgeFiles',id).catch(()=>{


    if(pending?.id===id){pending=undefined;reject(new Error('无法打开资料选择器'));}
  });});
}
