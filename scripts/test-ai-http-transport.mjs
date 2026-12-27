import assert from 'node:assert/strict';
import test from 'node:test';
import { readFile } from 'node:fs/promises';
import { stripTypeScriptTypes } from 'node:module';
const sources=await Promise.all(['models/AIChatModels.ets','services/AIHttpTransport.ets'].map(async file=>(await readFile(new URL('../entry/src/main/ets/'+file,import.meta.url),'utf8')).replace(/^import\s+.*from\s+['"].*['"];?\r?\n/gm,'')));
const stub=`export const captured=[];export let destroyed=0;const http={RequestMethod:{GET:'GET',POST:'POST',DELETE:'DELETE'},HttpDataType:{STRING:'STRING'},HttpProtocol:{HTTP1_1:'HTTP1_1'},createHttp(){return {async request(url,options){captured.push({url,options});return {responseCode:200,result:'{"data":[]}'};},destroy(){destroyed++;}};}};const util={Base64Helper:class{decodeSync(data){return Uint8Array.from(Buffer.from(data,'base64'));}}};`;
const logic=await import('data:text/javascript;base64,'+Buffer.from(stub+stripTypeScriptTypes(sources.join('\n'),{mode:'transform'})).toString('base64'));
const request={url:'https://example.com/v1/models',apiKey:'anonymous-test-key',body:'',connectTimeoutMs:15000,readTimeoutMs:30000};
test('model list GET retains original protocol selection, authorization and network policy',async()=>{const transport=new logic.NativeAIHttpTransport();await transport.send({...request,method:'GET'});const {options}=logic.captured.at(-1);assert.equal(options.usingProtocol,undefined);assert.equal(options.header.Authorization,'Bearer anonymous-test-key');assert.equal(options.extraData,undefined);assert.equal(options.usingProxy,undefined);assert.equal(options.remoteValidation,undefined);assert.equal(options.readTimeout,30000);});
test('chat POST retains default protocol, body and cancellation cleanup',async()=>{const transport=new logic.NativeAIHttpTransport();const before=logic.destroyed;await transport.send({...request,url:'https://example.com/v1/chat/completions',body:'{"messages":[]}'});const {options}=logic.captured.at(-1);assert.equal(options.method,'POST');assert.equal(options.usingProtocol,undefined);assert.equal(options.extraData,'{"messages":[]}');assert.equal(logic.destroyed,before+1);});

test('document upload passes raw bytes as multipart and DELETE has no body', async () => {
  const transport = new logic.NativeAIHttpTransport();
  await transport.send({...request, url:'https://example.com/v1/files',
    upload:{filename:'讲义.ppt', mime:'application/vnd.ms-powerpoint', base64:'AAEC/w=='}});
  const {options} = logic.captured.at(-1);
  assert.equal(options.header['Content-Type'],'multipart/form-data');
  assert.deepEqual(options.multiFormDataList[0],{ name:'purpose', contentType:'text/plain', data:'file-extract' });
  const file = options.multiFormDataList[1];
  assert.equal(file.remoteFileName,'讲义.ppt');
  assert.deepEqual([...new Uint8Array(file.data)],[0,1,2,255]);
  await transport.send({...request, url:'https://example.com/v1/files/file-example', method:'DELETE'});
  assert.equal(logic.captured.at(-1).options.method,'DELETE');
  assert.equal(logic.captured.at(-1).options.extraData,undefined);
});
