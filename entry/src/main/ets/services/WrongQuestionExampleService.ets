import fs from '@ohos.file.fs';
import { common } from '@kit.AbilityKit';
import { WrongQuestionStore } from './WrongQuestionStore';
import { createWrongQuestionExamples } from '../mock/WrongQuestionExamples';


export async function seedWrongQuestionExamples(context: common.Context,store: WrongQuestionStore): Promise<void> {
  if(!await store.needsExampleSeed())return;
  const root: string=context.filesDir+'/wrong-question-images';
  if(!await fs.access(root))await fs.mkdir(root,true);
  const path: string=root+'/image-demo-'+Date.now().toString()+'-'+Math.floor(Math.random()*1000000000).toString()+'.png';
  const uri: string='file://'+path;
  try{
    const bytes: Uint8Array=await context.resourceManager.getRawFileContent('wrong-questions/example-circuit.png');
    const buffer: ArrayBuffer=new Uint8Array(bytes).buffer as ArrayBuffer;
    const file: fs.File=await fs.open(path,fs.OpenMode.CREATE|fs.OpenMode.READ_WRITE);
    try{
      let offset: number=0;
      while(offset<buffer.byteLength){const count: number=await fs.write(file.fd,buffer.slice(offset));
        if(count<=0)throw new Error('示例图片保存失败');offset+=count;}
    }finally{await fs.close(file);}
    if(!await store.seedExamplesIfNeeded(createWrongQuestionExamples(uri,Date.now())))await store.queueCleanup([uri]);
  }catch(error){
    if(await fs.access(path))await store.queueCleanup([uri]);
    throw error as Error;
  }
}
