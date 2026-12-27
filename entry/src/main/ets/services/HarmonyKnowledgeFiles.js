import picker from '@ohos.file.picker';
import fs from '@ohos.file.fs';
import util from '@ohos.util';
import fileUri from '@ohos.file.fileuri';
import { MAX_KNOWLEDGE_BYTES, KNOWLEDGE_SUFFIXES, knowledgeFormat } from './KnowledgeFilePolicy.js';
export async function pickFiles(context) {
  const options=new picker.DocumentSelectOptions(); options.maxSelectNumber=10;
  options.fileSuffixFilters=['课程资料|'+KNOWLEDGE_SUFFIXES.map(ext=>'.'+ext).join(',')];
  const uris=await new picker.DocumentViewPicker(context).select(options);
  const results=[];let batchBytes=0;
  for(const uri of uris){
    const name=new fileUri.FileUri(uri).name;knowledgeFormat(name);
    const file=await fs.open(uri,fs.OpenMode.READ_ONLY);
    try {
      const chunks=[];let total=0;const buffer=new ArrayBuffer(65536);
      for(let n=await fs.read(file.fd,buffer);n>0;n=await fs.read(file.fd,buffer)){
        total+=n;if(total>MAX_KNOWLEDGE_BYTES)throw new Error(name+' 超过 20 MiB');
        chunks.push(new Uint8Array(buffer.slice(0,n)));
      }
      batchBytes+=total;if(batchBytes>40*1024*1024)throw new Error('本批资料超过 40 MiB，请分批导入');
      const bytes=new Uint8Array(total);let offset=0;
      for(const chunk of chunks){bytes.set(chunk,offset);offset+=chunk.length;}
      results.push({name,base64:new util.Base64Helper().encodeToStringSync(bytes)});
    } finally {await fs.close(file);}
  }
  return results;
}
