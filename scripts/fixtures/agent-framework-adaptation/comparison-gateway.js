import cryptoFramework from '@ohos.security.cryptoFramework';
import url from '@ohos.url';
import util from '@ohos.util';
export async function probe(nativeQuery) {
  const results=[];
  try {
    globalThis.URL=url.URL; globalThis.URLSearchParams=url.URLSearchParams; globalThis.TextEncoder=util.TextEncoder;
    globalThis.TextDecoder=util.TextDecoder;
    const random=cryptoFramework.createRandom();
    globalThis.crypto={randomUUID:()=>util.generateRandomUUID(),getRandomValues:(array)=>{array.set(random.generateRandomSync(array.byteLength).data);return array;}};
    globalThis.queueMicrotask=(callback)=>{Promise.resolve().then(callback).catch(error=>setTimeout(()=>{throw error;},0));};
    const adapter=await import('./adapter.js'); adapter.install();
    const cancellation=new AbortController(); cancellation.signal.throwIfAborted(); cancellation.abort(); let rejected=false; try{cancellation.signal.throwIfAborted();}catch(error){rejected=true;} if(!rejected)throw new Error('Cancellation adapter failed');
    for(const [name,load] of [['ai',()=>import('./ai.js')],['langgraph',()=>import('./langgraph.js')]]) {
      let timeout;
      try { const result=await Promise.race([(async()=>{const sdk=await load();return await sdk.probe(nativeQuery);})(),new Promise((resolve,reject)=>{timeout=setTimeout(()=>reject(new Error('Probe timeout after 10 seconds')),10000);})]); results.push({name,status:'pass',result}); } 
      catch(error) { results.push({name,status:'error',error:String(error),stack:String(error.stack)}); } finally {clearTimeout(timeout);}
    }
    return JSON.stringify(results);
  } catch(error) { return JSON.stringify({status:'adapter-error',error:String(error),stack:String(error.stack)}); }
}




