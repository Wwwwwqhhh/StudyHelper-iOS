import fs from '@ohos.file.fs';
import fileUri from '@ohos.file.fileuri';
export async function copyWrongQuestionImage(context,source){
  const root=context.filesDir+'/wrong-question-images';if(!await fs.access(root))await fs.mkdir(root,true);
  const suffix=(source.split('?')[0].match(/\.(png|jpe?g|webp|gif|heic)$/i)||[])[0]||'.jpg';
  const path=root+'/image-'+Date.now()+'-'+Math.floor(Math.random()*1e9)+suffix;
  let input,output;
  try{
    input=await fs.open(source,fs.OpenMode.READ_ONLY);output=await fs.open(path,fs.OpenMode.CREATE|fs.OpenMode.READ_WRITE);
    const buffer=new ArrayBuffer(64*1024);let total=0;
    for(let n=await fs.read(input.fd,buffer);n>0;n=await fs.read(input.fd,buffer)){
      total+=n;if(total>32*1024*1024)throw new Error('单张图片不能超过 32 MiB');
      let offset=0;while(offset<n){const chunk=buffer.slice(offset,n);const written=await fs.write(output.fd,chunk,{length:chunk.byteLength});
        if(written<=0)throw new Error('图片写入失败');offset+=written;}
    }
    if(!total)throw new Error('图片为空');return 'file://'+path;
  }catch(e){if(output){await fs.close(output);output=undefined;}if(await fs.access(path))await fs.unlink(path);throw e;}
  finally{if(input)await fs.close(input);if(output)await fs.close(output);}
}
export async function removeImage(context,uri){
  const prefix='file://'+context.filesDir+'/wrong-question-images/';
  if(!uri.startsWith(prefix)||!/^[A-Za-z0-9._-]+$/.test(uri.slice(prefix.length)))throw new Error('图片不在错题本私有目录');
  const path=uri.slice(7);if(await fs.access(path))await fs.unlink(path);
}
