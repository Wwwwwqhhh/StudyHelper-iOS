import { requireRuntimePlatform } from './RuntimePlatform.js';
import fs from '@ohos.file.fs';
import util from '@ohos.util';
import { knowledgeFormat, KNOWLEDGE_SUFFIXES, MAX_KNOWLEDGE_BYTES, validateKnowledgeText } from './KnowledgeFilePolicy.js';
export async function pickKnowledgeFiles(context, platform) {
  const adapter = requireRuntimePlatform(platform) === 'ios' ? await import('./IOSKnowledgeFiles.js') :
    platform === 'android' ? await import('./AndroidKnowledgeFiles.js') : await import('./HarmonyKnowledgeFiles.js');
  return adapter.pickFiles(context);
}
function checkPath(path, root) {


  if (!path.startsWith(root + '/knowledge-files/') || path.includes('..')) throw new Error('资料路径无效');
}
export async function saveKnowledgeFile(context, file) {
  const format = knowledgeFormat(file.name);
  const bytes = new util.Base64Helper().decodeSync(file.base64);


  if (bytes.length > MAX_KNOWLEDGE_BYTES) throw new Error('资料超过 20 MiB，请拆分后导入');
  const folder = context.filesDir + '/knowledge-files';
  try { await fs.mkdir(folder); } catch (error) { if (!await fs.access(folder)) throw error; }
  const path = folder + '/' + Date.now() + '-' + Math.random().toString(36).slice(2) + '.' + format;
  // A durable marker precedes the original copy. Restart recovery compares committed
  // DB paths before cleaning interrupted copies, so commit/marker removal is crash safe.
  const marker=path+'.pending.json';
  const journal=JSON.stringify({name:file.name});
  const markerFile=await fs.open(marker,fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY);
  try{await fs.write(markerFile.fd,journal);await fs.fsync(markerFile.fd);}catch(error){await fs.unlink(marker).catch(()=>{});throw error;}finally{await fs.close(markerFile);}


  if(await fs.readText(marker)!==journal){await fs.unlink(marker).catch(()=>{});throw new Error('无法保存导入恢复记录');}
  const output = await fs.open(path, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY).catch(async error=>{await fs.unlink(marker).catch(()=>{});throw error;});
  try { let offset=0; while(offset<bytes.length) { const chunk=bytes.slice(offset,offset+65536); const written=await fs.write(output.fd,chunk.buffer);if(written<=0 || written>chunk.byteLength)throw new Error('资料副本写入不完整'); offset+=written; } await fs.fsync(output.fd); }
  catch(error) { await fs.unlink(path).catch(()=>{});await fs.unlink(marker).catch(()=>{}); throw error; }
  finally { await fs.close(output); }
  return path;
}
export async function readKnowledgeFile(path, root) {
  checkPath(path,root);
  const file=await fs.open(path,fs.OpenMode.READ_ONLY);
  try {
    const chunks=[]; const buffer=new ArrayBuffer(65536); let total=0;
    for(let count=await fs.read(file.fd,buffer); count>0; count=await fs.read(file.fd,buffer)) {
      total+=count; if(total>MAX_KNOWLEDGE_BYTES) throw new Error('资料超过 20 MiB');
      chunks.push(new Uint8Array(buffer.slice(0,count)));
    }
    const bytes=new Uint8Array(total); let offset=0;
    for(const chunk of chunks){bytes.set(chunk,offset);offset+=chunk.length;}
    return new util.Base64Helper().encodeToStringSync(bytes);
  } finally {await fs.close(file);}
}
export async function removeKnowledgeFile(path,root){checkPath(path,root);if(await fs.access(path))await fs.unlink(path);await finishKnowledgeFile(path,root);}
export async function finishKnowledgeFile(path,root){checkPath(path,root);const marker=path+'.pending.json';if(await fs.access(marker))await fs.unlink(marker);}
export async function recoverKnowledgeFiles(root,publishedPaths){
  const folder=root+'/knowledge-files';if(!await fs.access(folder))return [];
  const unfinished=[];
  for(const name of await fs.listFile(folder)){


    const match = name.match(/^\d+-[a-z0-9]+\.([a-z]+)\.pending\.json$/);
    if(!match || !KNOWLEDGE_SUFFIXES.includes(match[1]))continue;
    const path=folder+'/'+name.slice(0,-'.pending.json'.length);


    if(publishedPaths.includes(path)){await finishKnowledgeFile(path,root);continue;}
    let title='未完成资料';try{title=JSON.parse(await fs.readText(folder+'/'+name)).name || title;}catch(_error){}
    await removeKnowledgeFile(path,root);unfinished.push(title);
  }
  return unfinished;
}
export function decodeKnowledgeText(base64){
  const bytes=new util.Base64Helper().decodeSync(base64);
  return validateKnowledgeText(util.TextDecoder.create('utf-8',{fatal:true}).decodeToString(bytes));
}
