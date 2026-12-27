import util from '@ohos.util';
export async function probe(nativeQuery) {
  try {
    globalThis.TextEncoder = util.TextEncoder;
    const adapter=await import('./adapter.js'); adapter.install();
    const sdk=await import('./openai.js');
    return JSON.stringify({status:'pass',result:await sdk.probe(nativeQuery)});
  } catch(error) { return JSON.stringify({status:'error',error:String(error),stack:String(error.stack)}); }
}

