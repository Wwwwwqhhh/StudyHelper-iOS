import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile,mkdtemp,rm,writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {tmpdir} from 'node:os';
import {stripTypeScriptTypes} from 'node:module';

async function load(file,prefix=''){
  const s=(await readFile(new URL('../entry/src/main/ets/services/'+file,import.meta.url),'utf8').catch(e=>{if(e.code==='ENOENT')return '';throw e})).replace(/^import .*;\r?\n/gm,'');
  return import('data:text/javascript;base64,'+Buffer.from(prefix+stripTypeScriptTypes(s,{mode:'transform'})).toString('base64'));
}

test('Chaoxing image download uses the webpage user agent and referer with cookies for the image host only',async()=>{
 let requested=false,destroyed=false,closed=false;const domains=[];const bytes=new Uint8Array([137,80,78,71]).buffer;
 globalThis.__wrongRemote={
   http:{RequestMethod:{GET:'GET'},HttpDataType:{ARRAY_BUFFER:'buffer'},createHttp(){return {async request(url,options){
     requested=true;assert.equal(url,'https://p.cldisk.com/fixture.png');
     assert.equal(options.header.Referer,'https://mooc1.chaoxing.com/');
     assert.equal(options.header['User-Agent'],'test-web-ua');assert.equal(options.header.Cookie,'image-host-cookie');
     return {responseCode:200,result:bytes,header:{'Content-Type':'image/png'}};
   },destroy(){destroyed=true}}}},
   fs:{OpenMode:{CREATE:1,READ_WRITE:2},async access(){return false},async mkdir(){},async open(){return {fd:1}},async write(fd,b){return b.byteLength},async close(){closed=true}},
   webview:{WebCookieManager:{async fetchCookie(origin){domains.push(origin);return 'image-host-cookie'}}},
 };
 try{
   const api=await load('WrongQuestionRemoteImages.ets',`const {http,fs,webview}=globalThis.__wrongRemote;const chaoxingWrongImageUrl=url=>url==='https://p.cldisk.com/fixture.png';const MOBILE_WEB_USER_AGENT='test-web-ua';`);
   const uri=await api.downloadChaoxingWrongImage({filesDir:'/private'},'https://p.cldisk.com/fixture.png');
   assert.match(uri,/^file:\/\/\/private\/wrong-question-images\//);assert.equal(requested,true);assert.equal(destroyed,true);assert.equal(closed,true);assert.deepEqual(domains,['https://p.cldisk.com']);
 }finally{delete globalThis.__wrongRemote}
});
test('managed image paths exclude traversal and external gallery photos',async()=>{
 const api=await load('WrongQuestionImageService.ets');assert.equal(typeof api.drainWrongQuestionImages,'function');
 assert.equal(api.isManagedWrongQuestionImage('file:///private/wrong-question-images/../a.jpg'),false);
 assert.equal(api.isManagedWrongQuestionImage('file:///private/wrong-question-images/a.jpg'),true);
 assert.equal(api.isManagedWrongQuestionImage('file:///gallery/original.jpg'),false);
});
test('Harmony image import copies the original bytes and closes every descriptor',async()=>{
 const dir=await mkdtemp(join(tmpdir(),'wrong-image-'));let api;
 try{
 const original=join(dir,'source.png');const bytes=Buffer.from([137,80,78,71,13,10,26,10,0,255,128,1]);await writeFile(original,bytes);
 const handles=new Map();let next=0,closed=0;
 const fsNative={OpenMode:{READ_ONLY:0,READ_WRITE:2,CREATE:64},async mkdir(p){const fs=await import('node:fs/promises');await fs.mkdir(p,{recursive:true})},async access(p){const fs=await import('node:fs/promises');return fs.access(p).then(()=>true,()=>false)},
 async open(p,m){const fs=await import('node:fs/promises');const h=await fs.open(p.replace(/^file:\/\//,''),m===0?'r':'w+');const fd=++next;handles.set(fd,h);return {fd}},
 async read(fd,b){return (await handles.get(fd).read(new Uint8Array(b))).bytesRead},async write(fd,b,options){return (await handles.get(fd).write(new Uint8Array(b,0,options.length))).bytesWritten},async close(f){await handles.get(f.fd??f).close();closed++},
 async unlink(p){const fs=await import('node:fs/promises');await fs.unlink(p)}};
 globalThis.__wrongFs=fsNative;
 api=await load('HarmonyWrongQuestionImages.js',`const fs=globalThis.__wrongFs; const fileUri={getUriFromPath:p=>'file://'+p};`);
 assert.equal(typeof api.copyWrongQuestionImage,'function');const result=await api.copyWrongQuestionImage({filesDir:dir},original);
 assert.deepEqual(await readFile(result.replace(/^file:\/\//,'')),bytes);assert.deepEqual(await readFile(original),bytes);assert.equal(closed,2);
 }finally{delete globalThis.__wrongFs;await rm(dir,{recursive:true,force:true})}
});
