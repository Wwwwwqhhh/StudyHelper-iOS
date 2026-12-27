
import util from '@ohos.util';
import url from '@ohos.url';
import cryptoFramework from '@ohos.security.cryptoFramework';
let loading;
export function loadAgentGraph(){
  if(!loading)loading=(async()=>{
    const adapter=await import('./generated/runtime-adapter.js');
    const random=cryptoFramework.createRandom();
    adapter.installRuntime({TextEncoder:util.TextEncoder,TextDecoder:util.TextDecoder,URL:url.URL,URLSearchParams:url.URLSearchParams,
      fillBytes:length=>random.generateRandomSync(length).data,randomUUID:()=>util.generateRandomUUID()});
    return await import('./generated/agent-runtime.js');
  })().catch(error=>{loading=undefined;throw error;});
  return loading;
}
