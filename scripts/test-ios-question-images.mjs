import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { stripTypeScriptTypes } from 'node:module';

const root=new URL('../',import.meta.url);
const read=path=>readFile(new URL(path,root),'utf8');
async function adapter(payload) {
  const code=(await read('entry/src/main/ets/services/IOSQuestionImage.js'))
    .replace(/^import .*;\r?\n/gm,'').replace(/^export /gm,'');
  const calls=[];
  const api=new Function('iosCall',code+';return {prepareIOSQuestionImage};')(async(operation,args)=>{
    calls.push({operation,args});return payload;
  });
  return {...api,calls};
}
test('iOS prepares a compatible image attachment without replacing the original URI',async()=>{
  const h=await adapter({mime:'image/jpeg',base64:'AA=='});
  const uri='file:///private/wrong-question-images/original.heic';
  assert.deepEqual(await h.prepareIOSQuestionImage(uri),{name:'question-image.jpg',text:'',mime:'image/jpeg',base64:'AA=='});
  assert.deepEqual(h.calls,[{operation:'prepareQuestionImage',args:{path:uri}}]);
});
test('supported MIME types retain their declared upload format',async()=>{
  for(const [mime,suffix] of [['image/jpeg','jpg'],['image/png','png'],['image/gif','gif'],['image/webp','webp']]) {
    const h=await adapter({mime,base64:'AA=='});const image=await h.prepareIOSQuestionImage('file:///image');
    assert.equal(image.name,'question-image.'+suffix);assert.equal(image.mime,mime);
  }
});
test('malformed native payloads and over-limit copies cannot enter an AI request',async()=>{
  for(const payload of [null,{},[],{mime:'image/heic',base64:'AA=='},{mime:'constructor',base64:'AA=='},
    {mime:'image/png',base64:''},{mime:'image/jpeg',base64:42},
    {mime:'image/jpeg',base64:'A'.repeat(Math.ceil(8*1024*1024/3)*4+4)}]) {
    const h=await adapter(payload);await assert.rejects(h.prepareIOSQuestionImage('file:///image'),/无法准备/);
  }
});

async function reader(platform,prepare) {
  const text=await read('entry/src/main/ets/services/WrongQuestionTitleNative.ets');
  const section=text.slice(text.indexOf('export async function readWrongTitleImages'))
    .replace(/^export /gm,'').replace(/await import\('\.\/IOSQuestionImage'\)/g,'await loadIOS()');
  const code=stripTypeScriptTypes(section,{mode:'transform'}),calls=[];
  const data=Buffer.from([0x89,0x50,0x4e,0x47,1,2,3,4]);
  const fs={OpenMode:{READ_ONLY:0},async open(){calls.push('open');return {fd:1};},async stat(){return {size:data.length};},
    async read(fd,buffer){new Uint8Array(buffer).set(data);return data.length;},async close(){calls.push('close');}};
  const util={Base64Helper:class{encodeToStringSync(bytes){return Buffer.from(bytes).toString('base64');}}};
  const api=new Function('currentPlatform','loadIOS','fs','util',code+';return {readWrongTitleImages};')(
    ()=>platform,async()=>{calls.push('ios');return {prepareIOSQuestionImage:prepare};},fs,util);
  return {...api,calls};
}
test('actual iOS wrong-question reader uses its own normalizer for HEIC and large originals',async()=>{
  const paths=[],h=await reader('ios',async uri=>{paths.push(uri);return {name:'copy.jpg',text:'',mime:'image/jpeg',base64:'AA=='};});
  const item={content:{images:['file:///private/wrong-question-images/a.heic','file:///private/wrong-question-images/b.png']}};
  const result=await h.readWrongTitleImages(item,()=>false);
  assert.equal(result.length,2);assert.deepEqual(paths,item.content.images);assert.deepEqual(h.calls,['ios','ios']);
});
test('Android and Harmony readers retain their existing byte-based MIME detection',async()=>{
  for(const platform of ['android','harmony']) {
    const h=await reader(platform,()=>assert.fail('must not load iOS image adapter'));
    const result=await h.readWrongTitleImages({content:{images:['file:///private/photo.png']}},()=>false);
    assert.equal(result[0].mime,'image/png');assert.deepEqual(h.calls,['open','close']);
  }
});
test('cancelling during native preparation discards the copy before processing another question image',async()=>{
  let cancelled=false,count=0;
  const h=await reader('ios',async()=>{count++;cancelled=true;return {name:'copy.jpg',text:'',mime:'image/jpeg',base64:'AA=='};});
  const images=['file:///a.heic','file:///b.heic'];
  assert.equal(await h.readWrongTitleImages({content:{images}},()=>cancelled),undefined);assert.equal(count,1);
});
test('unknown platforms and remote image URLs do not invoke native image adapters',async()=>{
  const unknown=await reader('unsupported',()=>assert.fail('unsupported platform'));
  assert.equal(await unknown.readWrongTitleImages({content:{images:['file:///a.png']}},()=>false),undefined);
  assert.deepEqual(unknown.calls,[]);
  const ios=await reader('ios',()=>assert.fail('remote image'));
  assert.equal(await ios.readWrongTitleImages({content:{images:['https://example.invalid/a.png']}},()=>false),undefined);
  assert.deepEqual(ios.calls,[]);
});
test('native normalization is sandboxed, bounded, orientation-aware and never writes over the original',async()=>{
  const native=await read('.arkui-x/ios/app/StudyHelperIOSBridge.mm');
  const start=native.indexOf('- (NSDictionary *)questionImageData:');
  const body=native.slice(start,native.indexOf('- (void)publishWidget:',start));
  assert.ok(start>=0);assert.match(body,/maximum:32\*1024\*1024 request:request/);
  assert.match(body,/SHPrivateRoot\(path\)/);assert.match(body,/isEqualToString:@"wrong-question-images"/);
  assert.match(body,/kCGImageSourceCreateThumbnailWithTransform:@YES/);assert.match(body,/kCGImageSourceThumbnailMaxPixelSize:@3072/);
  assert.match(body,/encoded.length <= 8\*1024\*1024/);assert.match(body,/continueFileRequest:request/);
  assert.match(body,/@finally/);assert.match(body,/CGImageRelease\(thumbnail\)/);
  assert.doesNotMatch(body,/writeToFile|writeToURL|removeItem|unlink|UIImageWriteToSavedPhotosAlbum/);
});
