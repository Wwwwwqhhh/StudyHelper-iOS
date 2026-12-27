import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { createHash } from 'node:crypto';
import { stripTypeScriptTypes } from 'node:module';

const root = new URL('../entry/src/main/ets/services/', import.meta.url);
const source = async name => (await readFile(new URL(name, root), 'utf8')).replace(/^import[\s\S]*?;\r?\n/gm, '');
const code = stripTypeScriptTypes((await Promise.all(['LocalSpeechModel.ets', 'LocalSpeechModelStore.ets', 'IOSNarrationModelDownloadStore.ets'].map(source))).join('\n'), {mode:'transform'}).replace(/^export /gm,'');
const factory = new Function('fs','hash','http','util',code+';return {IOSNarrationModelDownloadStore,LocalSpeechModelStore};');
const MiB=1024*1024;
const turn=()=>new Promise(resolve=>setImmediate(resolve));
const digest=bytes=>createHash('sha256').update(bytes).digest('hex');

function harness(options={}) {
 const disk=options.disk??new Map(), requests=[],states=[],events=[];
 const remote=new Map([['model.int8.onnx',Buffer.alloc(options.modelSize??(2*MiB+17),37)],['lexicon.txt',options.lexiconSize?Buffer.alloc(options.lexiconSize,91):Buffer.from('fixture lexicon\n')],['tokens.txt',Buffer.from('fixture tokens\n')],['LICENSE',Buffer.from('fixture license\n')]]);
 const modes={CREATE:1,READ_WRITE:2,TRUNC:4,APPEND:8};
 const fs={OpenMode:modes,async access(p){return disk.has(p)},async mkdir(p){disk.set(p,Buffer.alloc(0))},async stat(p){if(!disk.has(p))throw Error('ENOENT');return {size:disk.get(p).length}},async readText(p){if(!disk.has(p))throw Error('ENOENT');return disk.get(p).toString()},async unlink(p){disk.delete(p)},async rename(a,b){if(options.rename)await options.rename(a,b);if(!disk.has(a))throw Error('ENOENT');disk.set(b,disk.get(a));disk.delete(a)},async open(p,mode){if(!disk.has(p)||(mode&modes.TRUNC))disk.set(p,Buffer.alloc(0));events.push(['open',p]);return {fd:p}},async write(p,text){disk.set(p,Buffer.from(text));return Buffer.byteLength(text)},writeSync(p,bytes){if(options.writeError)throw Error('disk full');const data=Buffer.from(bytes);const n=Math.min(data.length,options.shortWrite??data.length);disk.set(p,Buffer.concat([disk.get(p),data.subarray(0,n)]));events.push(['write',p,n]);return n},async fsync(p){events.push(['fsync',p])},async close(p){events.push(['close',p.fd])}};
 let created=0,destroyed=0;
 const http={RequestMethod:{GET:'GET',HEAD:'HEAD'},HttpDataType:{ARRAY_BUFFER:2},createHttp(){created++;return {destroy(){destroyed++},async request(url,request){
  const name=url.split('/').at(-1),bytes=remote.get(name),call={url,name,request};requests.push(call);
  const normal=()=>{
   if(request.method==='HEAD')return {responseCode:200,header:{'Content-Length':String(bytes.length)}};
   const match=request.header.Range.match(/^bytes=(\d+)-(\d+)$/);assert.ok(match,'all iOS transfers must be bounded ranges');
   const start=Number(match[1]),end=Number(match[2]);assert.ok(end-start+1<=MiB);
   const result=Uint8Array.from(bytes.subarray(start,end+1)).buffer;
   return {responseCode:206,header:{'Content-Range':`bytes ${start}-${end}/${bytes.length}`},result};
  };
  return options.respond?options.respond(call,normal):normal();
 }}}};
 const hash={async hash(p){return digest(disk.get(p))}};
 const classes=factory(fs,hash,http,{Base64Helper:class{decodeSync(text){return Uint8Array.from(Buffer.from(text,'base64'))}}});
 const profile={version:'narration-fixture',sources:['https://mirror.invalid/revision/','https://publisher.invalid/revision/'],files:[{name:'model.int8.onnx',size:remote.get('model.int8.onnx').length,sha256:digest(remote.get('model.int8.onnx'))},...['lexicon.txt','tokens.txt','LICENSE'].map(name=>({name,size:100000,sha256:''}))],missingMessage:'缺少朗读模型'};
 const store=new classes.IOSNarrationModelDownloadStore(profile);
 if(!options.realBackoff)store.pause=async()=>store.checkCancelled();
 store.observe(s=>states.push({...s}));
 return {store,profile,disk,remote,requests,states,events,fs,hash,classes,context:{filesDir:'/private'},root:'/private/narration-fixture/',counts:()=>({created,destroyed})};
}

test('iOS narration ranges are bounded, fsynced and verified; repeated install reuses every file',async()=>{
 const h=harness();const first=h.store.download(h.context);assert.equal(h.store.download(h.context),first);await first;
 assert.equal(await h.store.ready(h.context),true);assert.equal(h.states.at(-1).phase,'ready');
 assert.equal(h.requests.filter(c=>c.name==='model.int8.onnx').length,3);
 for(const [name,bytes] of h.remote)assert.deepEqual(h.disk.get(h.root+name),bytes);
 const chunks=h.requests.filter(c=>c.request.method==='GET').length;
 assert.ok(h.events.filter(e=>e[0]==='fsync').length>=chunks);
 const count=h.requests.length;await h.store.download(h.context);assert.equal(h.requests.length,count);assert.deepEqual(h.counts(),{created:count,destroyed:count});
});

test('cancel after a durable chunk retains bytes and a new store resumes at the exact offset',async()=>{
 const h=harness();h.store.observe(s=>{if(s.phase==='downloading'&&s.received===MiB)h.store.cancel()});
 await h.store.download(h.context);assert.equal(h.disk.get(h.root+'model.int8.onnx.part').length,MiB);assert.equal(h.states.at(-1).phase,'error');
 const next=harness({disk:h.disk});await next.store.download(next.context);
 assert.equal(next.requests[0].request.header.Range,`bytes=${MiB}-${2*MiB-1}`);assert.equal(await next.store.ready(next.context),true);
 assert.ok(next.states.some(s=>s.phase==='downloading'&&s.received===MiB));
});

test('a stalled native request is bounded and cancel releases the request immediately',async()=>{
 const h=harness({respond(){return new Promise(()=>{})}});const work=h.store.download(h.context);await turn();h.store.cancel();await work;
 assert.equal(h.requests.length,1);assert.deepEqual(h.counts(),{created:1,destroyed:1});assert.match(h.states.at(-1).error,/取消/);
});

test('idle timeout retries a different source without losing completed ranges',async t=>{
 t.mock.timers.enable({apis:['setTimeout']});let stalled=true;
 const h=harness({respond(call,normal){if(stalled&&call.request.header.Range===`bytes=${MiB}-${2*MiB-1}`){stalled=false;return new Promise(()=>{})}return normal()}});
 const work=h.store.download(h.context);await turn();assert.equal(h.disk.get(h.root+'model.int8.onnx.part').length,MiB);
 t.mock.timers.tick(60000);await work;
 const retried=h.requests.find(c=>c.url.startsWith('https://publisher.invalid/')&&c.name==='model.int8.onnx');assert.equal(retried.request.header.Range,`bytes=${MiB}-${2*MiB-1}`);assert.equal(await h.store.ready(h.context),true);
 assert.equal(h.counts().created,h.counts().destroyed);
});

test('a server ignoring range or returning a wrong range cannot overwrite a valid checkpoint',async()=>{
 for(const mode of ['ignored','wrong-range','short-body']){
  const h=harness({respond(call,normal){const value=normal();if(call.name==='model.int8.onnx'){if(mode==='ignored')value.responseCode=200;if(mode==='wrong-range')value.header={'Content-Range':'bytes 0-1/3'};if(mode==='short-body')value.result=new ArrayBuffer(1);}return value;}});
  h.disk.set(h.root+'model.int8.onnx.part',h.remote.get('model.int8.onnx').subarray(0,321));await h.store.download(h.context);
  assert.equal(h.disk.get(h.root+'model.int8.onnx.part').length,321);assert.equal(await h.store.ready(h.context),false);assert.match(h.states.at(-1).error,/分段响应/);
 }
});

test('unsupported HEAD falls back to a one-byte range and caches auxiliary sizes for restart',async()=>{
 const h=harness({respond(call,normal){return call.request.method==='HEAD'?{responseCode:405,header:{}}:normal()}});await h.store.download(h.context);
 assert.equal(await h.store.ready(h.context),true);assert.ok(h.requests.some(c=>c.request.header.Range==='bytes=0-0'));
 h.disk.delete(h.root+'lexicon.txt.verified');h.disk.set(h.root+'lexicon.txt.part',h.remote.get('lexicon.txt').subarray(0,3));h.disk.delete(h.root+'lexicon.txt');
 const next=harness({disk:h.disk,respond(call,normal){assert.notEqual(call.request.method,'HEAD');return normal()}});await next.store.download(next.context);
 assert.equal(next.requests[0].request.header.Range,`bytes=3-${h.remote.get('lexicon.txt').length-1}`);assert.equal(await next.store.ready(next.context),true);
});

test('marker publication failure recovers the completed weight without downloading it again',async()=>{
 let fail=true;const h=harness({rename(a){if(fail&&a.endsWith('model.int8.onnx.verified.tmp')){fail=false;throw Error('marker publication failure')}}});
 await h.store.download(h.context);assert.ok(h.disk.has(h.root+'model.int8.onnx'));assert.equal(await h.store.ready(h.context),false);
 const before=h.requests.filter(c=>c.name==='model.int8.onnx').length;await h.store.download(h.context);assert.equal(await h.store.ready(h.context),true);
 assert.equal(h.requests.filter(c=>c.name==='model.int8.onnx').length,before);
});

test('auxiliary journal recovers a published file and cannot bless an arbitrary unmarked file',async()=>{
 let fail=true;const h=harness({rename(a){if(fail&&a.endsWith('lexicon.txt.verified.tmp')){fail=false;throw Error('marker publication failure')}}});
 await h.store.download(h.context);const before=h.requests.filter(c=>c.name==='lexicon.txt'&&c.request.method==='GET').length;
 await h.store.download(h.context);assert.equal(await h.store.ready(h.context),true);assert.equal(h.requests.filter(c=>c.name==='lexicon.txt'&&c.request.method==='GET').length,before);
 h.disk.delete(h.root+'tokens.txt.verified');h.disk.set(h.root+'tokens.txt',Buffer.alloc(h.remote.get('tokens.txt').length,1));
 await h.store.download(h.context);assert.deepEqual(h.disk.get(h.root+'tokens.txt'),h.remote.get('tokens.txt'));
});

test('short native writes complete and a disk-full failure stops without repeated downloads',async()=>{
 const short=harness({shortWrite:32768});await short.store.download(short.context);assert.equal(await short.store.ready(short.context),true);
 const full=harness({writeError:true});await full.store.download(full.context);assert.equal(full.requests.length,1);assert.match(full.states.at(-1).error,/存储空间/);assert.equal(full.events.filter(e=>e[0]==='close').length,1);
});

test('corrupt weights never become ready and are replaced from the pinned source',async()=>{
 let corrupted=false;const h=harness({respond(call,normal){const response=normal();if(!corrupted&&call.name==='model.int8.onnx'){corrupted=true;new Uint8Array(response.result)[0]^=1;}return response;}});
 await h.store.download(h.context);assert.equal(await h.store.ready(h.context),true);assert.ok(h.requests.some(c=>c.url.startsWith('https://publisher.invalid/')&&c.request.header.Range==='bytes=0-1048575'));
});

test('platform routing keeps the original narration profile and original non-iOS store',async()=>{
 const model=await source('LocalNarrationModel.ets');
 const text=stripTypeScriptTypes(model,{mode:'transform'}).replace(/^export /gm,'');
 const make=new Function('LocalSpeechModelStore','IOSNarrationModelDownloadStore','currentPlatform',text+';return localNarrationModelStore;');
 const h=harness();
 for(const platform of ['ios','android','harmony']){
  const result=make(h.classes.LocalSpeechModelStore,h.classes.IOSNarrationModelDownloadStore,()=>platform);
  assert.equal(result instanceof h.classes.IOSNarrationModelDownloadStore,platform==='ios');
  const profile=result.downloadProfile??result.profile;assert.equal(profile.version,'melotts-zh-en-int8-429313d');assert.equal(profile.files[0].size,53517430);assert.equal(profile.files[0].sha256,'f085f5079e05f039b800aeb542f5253c26a303211b0c6465d0d9387977855a63');
  assert.deepEqual(profile.sources,['https://hf-mirror.com/csukuangfj/vits-melo-tts-zh_en/resolve/429313da50f2c58c4dcfb6e55715d46c9752c847/','https://huggingface.co/csukuangfj/vits-melo-tts-zh_en/resolve/429313da50f2c58c4dcfb6e55715d46c9752c847/']);
  if(platform==='ios'){
   assert.deepEqual(profile.files.slice(1).map(f=>f.size),[6837650,655,1053]);assert.ok(profile.files.slice(1).every(f=>/^[0-9a-f]{64}$/.test(f.sha256)));
  }else assert.deepEqual(profile.files.slice(1),[{name:'lexicon.txt',size:10000000,sha256:''},{name:'tokens.txt',size:16384,sha256:''},{name:'LICENSE',size:16384,sha256:''}]);
  assert.equal(profile.missingMessage,'请先在「语音识别设置 → 本地识别」中下载本地朗读模型');
 }
});

test('pinned narration auxiliary files ignore a stale 20-byte size cache and never issue HEAD',async()=>{
 const h=harness({respond(call,normal){assert.notEqual(call.request.method,'HEAD');return normal()}});
 h.profile.files=h.profile.files.map(file=>({name:file.name,size:h.remote.get(file.name).length,sha256:digest(h.remote.get(file.name))}));
 h.disk.set(h.root+'lexicon.txt.size',Buffer.from('20'));
 await h.store.download(h.context);assert.equal(await h.store.ready(h.context),true);assert.deepEqual(h.disk.get(h.root+'lexicon.txt'),h.remote.get('lexicon.txt'));
});

test('pinned auxiliary files retain a previously verified size-and-digest marker',async()=>{
 const h=harness();h.profile.files=h.profile.files.map(file=>({name:file.name,size:h.remote.get(file.name).length,sha256:digest(h.remote.get(file.name))}));
 for(const file of h.profile.files){h.disk.set(h.root+file.name,h.remote.get(file.name));h.disk.set(h.root+file.name+'.verified',Buffer.from(file.size+':'+file.sha256));}
 await h.store.download(h.context);assert.equal(await h.store.ready(h.context),true);assert.equal(h.requests.length,0);
});

test('a mirror returning the complete pinned dictionary preserves and resumes a disk checkpoint',async()=>{
 let source;const h=harness({lexiconSize:2*MiB+37,respond(call,normal){if(call.name==='lexicon.txt')return {responseCode:200,header:{},result:Uint8Array.from(source.remote.get('lexicon.txt')).buffer};return normal()}});source=h;
 h.profile.files=h.profile.files.map(file=>({name:file.name,size:h.remote.get(file.name).length,sha256:digest(h.remote.get(file.name))}));
 h.store.observe(s=>{if(s.phase==='downloading'&&s.received===h.remote.get('model.int8.onnx').length+MiB)h.store.cancel()});
 await h.store.download(h.context);assert.equal(h.disk.get(h.root+'lexicon.txt.part').length,MiB);
 const next=harness({disk:h.disk,lexiconSize:2*MiB+37,respond(call,normal){if(call.name==='lexicon.txt')return {responseCode:200,header:{},result:Uint8Array.from(h.remote.get('lexicon.txt')).buffer};return normal()}});
 next.profile.files=h.profile.files;await next.store.download(next.context);
 const request=next.requests.find(c=>c.name==='lexicon.txt');assert.equal(request.request.header.Range,`bytes=${MiB}-${2*MiB-1}`);assert.equal(await next.store.ready(next.context),true);assert.deepEqual(next.disk.get(next.root+'lexicon.txt'),h.remote.get('lexicon.txt'));
});

test('a full dictionary with incorrect bytes fails SHA-256 and never activates narration',async()=>{
 const h=harness({lexiconSize:MiB+17,respond(call,normal){if(call.name==='lexicon.txt')return {responseCode:200,header:{},result:new ArrayBuffer(MiB+17)};return normal()}});
 h.profile.files=h.profile.files.map(file=>({name:file.name,size:h.remote.get(file.name).length,sha256:digest(h.remote.get(file.name))}));
 await h.store.download(h.context);assert.equal(await h.store.ready(h.context),false);assert.equal(h.disk.has(h.root+'lexicon.txt.verified'),false);assert.match(h.states.at(-1).error,/校验失败/);
});

test('an unmarked complete weight is verified and reused without any weight request',async()=>{
 const h=harness();h.disk.set(h.root+'model.int8.onnx',h.remote.get('model.int8.onnx'));
 await h.store.download(h.context);assert.equal(await h.store.ready(h.context),true);assert.equal(h.requests.some(c=>c.name==='model.int8.onnx'),false);
});

test('cancelling auxiliary metadata lookup keeps installed weights and releases the native request',async()=>{
 const h=harness({respond(){return new Promise(()=>{})}});h.disk.set(h.root+'model.int8.onnx',h.remote.get('model.int8.onnx'));h.disk.set(h.root+'model.int8.onnx.verified',Buffer.from(h.profile.files[0].sha256));
 const work=h.store.download(h.context);await turn();assert.equal(h.requests[0].request.method,'HEAD');h.store.cancel();await work;
 assert.equal(h.requests.length,1);assert.ok(h.disk.has(h.root+'model.int8.onnx.verified'));assert.equal(h.counts().created,h.counts().destroyed);
});

test('cancel during retry backoff cannot issue another network request',async t=>{
 t.mock.timers.enable({apis:['setTimeout']});const h=harness({realBackoff:true,respond(){throw Error('offline')}});
 const work=h.store.download(h.context);await turn();h.store.cancel();await work;t.mock.timers.tick(10000);
 assert.equal(h.requests.length,1);assert.match(h.states.at(-1).error,/取消/);
});

test('oversized metadata is rejected without publishing an auxiliary marker',async()=>{
 const h=harness({modelSize:17,respond(call,normal){if(call.name==='lexicon.txt')return call.request.method==='HEAD'?{responseCode:200,header:{'Content-Length':'100001'}}:{responseCode:206,header:{'Content-Range':'bytes 0-0/100001'},result:new ArrayBuffer(1)};return normal()}});
 await h.store.download(h.context);assert.equal(await h.store.ready(h.context),false);assert.equal(h.disk.has(h.root+'lexicon.txt.verified'),false);assert.equal(h.disk.has(h.root+'lexicon.txt.part'),false);
});

test('cancellation during digest verification never publishes a ready model',async()=>{
 const h=harness();h.hash.hash=async path=>{h.store.cancel();return digest(h.disk.get(path))};
 await h.store.download(h.context);assert.equal(await h.store.ready(h.context),false);assert.ok(h.disk.has(h.root+'model.int8.onnx.part'));assert.equal(h.disk.has(h.root+'model.int8.onnx.verified'),false);
});

test('a complete small 200 response is accepted while malformed cached sizes are reprobed',async()=>{
 const h=harness({modelSize:17,respond(call,normal){const response=normal();if(call.request.method==='GET')response.responseCode=200;return response;}});
 h.disk.set(h.root+'lexicon.txt.size',Buffer.from('999999999'));
 await h.store.download(h.context);assert.equal(await h.store.ready(h.context),true);assert.ok(h.requests.some(c=>c.name==='lexicon.txt'&&c.request.method==='HEAD'));
});

test('pinned tiny narration companion texts are restored without HTTP and verified by their expected digests',async()=>{
 const h=harness({respond(){throw Error('network must not be used for companion texts')}});
 h.profile.version='melotts-zh-en-int8-429313d';
 for(const file of [
  {name:'tokens.txt',size:655,sha256:'d18664a7e12bd7ea1022ddaf951e534e136815016c5a809d6b64156bffb4369d'},
  {name:'LICENSE',size:1053,sha256:'88a50e5a02bbc2a5c2f084dc19da751aa97b1690f5fda76cd8005c8634d1ca70'}]){
  const path=h.store.directory(h.context)+'/'+file.name+'.part';
  const value=await h.store.transfer(path,file,file.size,0);assert.equal(value,file.sha256);assert.equal(h.disk.get(path).length,file.size);
 }
 assert.equal(h.requests.length,0);
});
