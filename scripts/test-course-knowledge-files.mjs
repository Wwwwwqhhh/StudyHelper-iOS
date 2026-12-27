import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
const policy=await readFile(new URL('../entry/src/main/ets/services/KnowledgeFilePolicy.js',import.meta.url),'utf8');
const api=await import('data:text/javascript;base64,'+Buffer.from(policy).toString('base64'));
test('knowledge import accepts full UTF-8 text rather than chat attachment preview limits',()=>{
  assert.equal(api.validateKnowledgeText('中文资料\n'.repeat(30000)).length,150000);
  assert.equal(api.validateKnowledgeText('\uFEFF资料'),'资料');
  assert.equal(api.knowledgeFormat('课程.PDF'),'pdf');
  assert.equal(api.knowledgeFormat('notes.MD'),'md');
  for(const format of ['ppt','pptx','png','jpg','jpeg','webp'])assert.equal(api.knowledgeFormat('material.'+format),format);
});
test('knowledge import explicitly rejects empty, unsupported, corrupt or excessive text',()=>{
  for(const text of ['', ' \n ', 'invalid\uFFFD','x'.repeat(2000001)])assert.throws(()=>api.validateKnowledgeText(text));
  for(const name of ['notes.docx','photo.svg','photo.gif','pdf'])assert.throws(()=>api.knowledgeFormat(name));
});
const native=await readFile(new URL('../entry/src/main/ets/services/NativeKnowledgeFiles.js',import.meta.url),'utf8');
const factory=native.replace(/^import .*;\r?\n/gm,'').replace(/export /g,'')+`\nexport {saveKnowledgeFile,readKnowledgeFile,removeKnowledgeFile,decodeKnowledgeText,finishKnowledgeFile,recoverKnowledgeFiles};`;
function fakeSource(failWrite=false,partialWrite=false){
  return `let files=new Map(),closed=0,deleted=0;let fs={OpenMode:{CREATE:1,WRITE_ONLY:2,READ_ONLY:4},mkdir:async()=>{},access:async(path)=>path.endsWith('/knowledge-files')||files.has(path),open:async(path)=>({fd:path}),write:async(path,buffer)=>{if(${failWrite} && !path.endsWith('.json'))throw new Error('disk full');const chunk=Buffer.from(buffer).subarray(0,${partialWrite} && !path.endsWith('.json')?10000:Buffer.from(buffer).length);files.set(path,Buffer.concat([files.get(path)||Buffer.alloc(0),chunk]));return chunk.byteLength;},close:async()=>{closed++;},unlink:async(path)=>{files.delete(path);deleted++;},read:async()=>0,fsync:async()=>{},readText:async(path)=>files.get(path).toString(),listFile:async(folder)=>[...files.keys()].filter(path=>path.startsWith(folder+'/')).map(path=>path.slice(folder.length+1))};
  const util={Base64Helper:class{decodeSync(s){return new Uint8Array(Buffer.from(s,'base64'))}encodeToStringSync(b){return Buffer.from(b).toString('base64')}},TextDecoder:{create:(_,options)=>({decodeToString:bytes=>new TextDecoder('utf-8',options).decode(bytes)})}};
  ${policy.replace(/export /g,'')}
  ${factory}
  export function state(){return {files:[...files],closed,deleted};}`;
}
test('private copy keeps complete original, validates UTF-8 and denies path traversal',async()=>{
  const api=await import('data:text/javascript;base64,'+Buffer.from(fakeSource()).toString('base64'));
  const raw=Buffer.from('网络资料'.repeat(5000));
  const path=await api.saveKnowledgeFile({filesDir:'/private'},{name:'课件.txt',base64:raw.toString('base64')});
  assert.match(path,/^\/private\/knowledge-files\/.+\.txt$/);
  assert.deepEqual(api.state().files.find(([name])=>name===path)[1],raw);
  assert.equal(api.state().closed,2);
  assert.equal(api.decodeKnowledgeText(raw.toString('base64')),'网络资料'.repeat(5000));
  assert.throws(()=>api.decodeKnowledgeText(Buffer.from([0xff]).toString('base64')));
  await assert.rejects(api.readKnowledgeFile('/private/knowledge-files/../secret','/private'),/路径无效/);
  await assert.rejects(api.removeKnowledgeFile('/other/file','/private'),/路径无效/);
});
test('failed private copy cleans temporary file and always closes descriptor',async()=>{
  const api=await import('data:text/javascript;base64,'+Buffer.from(fakeSource(true)).toString('base64'));
  await assert.rejects(api.saveKnowledgeFile({filesDir:'/private'},{name:'x.txt',base64:'eA=='}),/disk full/);
  assert.deepEqual(api.state(),{files:[],closed:2,deleted:2});
});
test('private copy handles partial native writes across multiple chunks without truncation',async()=>{
  const api=await import('data:text/javascript;base64,'+Buffer.from(fakeSource(false,true)).toString('base64'));
  const raw=Buffer.from('完整资料'.repeat(50000));
  await api.saveKnowledgeFile({filesDir:'/private'},{name:'x.md',base64:raw.toString('base64')});
  assert.deepEqual(api.state().files.find(([name])=>!name.endsWith('.json'))[1],raw);assert.equal(api.state().closed,2);
});
test('restart journal cleans incomplete copies and marks them retryable while preserving committed originals',async()=>{
  const api=await import('data:text/javascript;base64,'+Buffer.from(fakeSource()+'\n// recovery-test').toString('base64'));
  const pending=await api.saveKnowledgeFile({filesDir:'/private'},{name:'未完成.pdf',base64:'eA=='});
  const committed=await api.saveKnowledgeFile({filesDir:'/private'},{name:'完成.txt',base64:'eQ=='});
  const recovered=await api.recoverKnowledgeFiles('/private',[committed]);
  assert.deepEqual(recovered,['未完成.pdf']);
  assert.deepEqual(api.state().files.map(([path])=>path),[committed]);
  assert.ok(!api.state().files.some(([path])=>path===pending));
  assert.deepEqual(await api.recoverKnowledgeFiles('/private',[committed]),[]);
});
test('restart preserves a historical committed PDF whose marker cleanup failed before replacement',async()=>{
  const api=await import('data:text/javascript;base64,'+Buffer.from(fakeSource()+'\n// historical-recovery-test').toString('base64'));
  // Both copies were published to retained revisions; the old journal remained
  // after a cleanup failure, then replacement published the new PDF.
  const old=await api.saveKnowledgeFile({filesDir:'/private'},{name:'old.pdf',base64:'eA=='});
  const current=await api.saveKnowledgeFile({filesDir:'/private'},{name:'new.pdf',base64:'eQ=='});
  await api.finishKnowledgeFile(current,'/private');
  assert.deepEqual(await api.recoverKnowledgeFiles('/private',[old,current]),[]);
  assert.deepEqual(api.state().files.map(([path])=>path).sort(),[old,current].sort());
});
