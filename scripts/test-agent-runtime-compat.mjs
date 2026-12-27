import assert from 'node:assert/strict';
import test from 'node:test';
import { execFileSync } from 'node:child_process';
import { runGraph } from '../tools/agent-runtime/src/graph.mjs';

for (const composite of [false,true]) test(`generated graph runs with broken native iterable Set: composite=${composite}`,()=>{
  const script=`import assert from 'node:assert/strict';
const OriginalSet=globalThis.Set;
class BrokenIterableSet extends OriginalSet {constructor(values){super();if(values!=null)throw Error('native iterable construction is broken');}}
globalThis.Set=BrokenIterableSet;
const {runGraph}=await import(${JSON.stringify(new URL('../entry/src/main/ets/agent/generated/agent-runtime.js',import.meta.url).href)});
const composite=${composite};let calls=0,tools=0;
const definitions=['query_a','query_b'].map(name=>({type:'function',function:{name,parameters:{type:'object',properties:{}}}}));
const result=JSON.parse(await runGraph(JSON.stringify({runId:'r',sessionId:'s',userText:'anonymous',historyJson:'[]',toolsJson:JSON.stringify(composite?definitions:[]),nowDate:'2026-11-01'}),{
  isCancelled(){return false},async complete(){calls++;return JSON.stringify(composite&&calls<3?{status:'tools',toolCalls:[{id:'call-'+calls,type:'function',function:{name:calls===1?'query_a':'query_b',arguments:'{}'}}]}:{status:'success',text:'anonymous success'})},
  async execute(){tools++;return '{"status":"ok","data":"anonymous","message":"","actionId":""}'}
}));
assert.equal(result.status,'completed');assert.equal(calls,composite?3:1);assert.equal(tools,composite?2:0);
assert.equal(globalThis.Set,BrokenIterableSet,'framework must not replace global Set');
console.log('passed');`;
  assert.equal(execFileSync(process.execPath,['--input-type=module','-e',script],{encoding:'utf8'}).trim(),'passed');
});

test('runtime diagnostics omit exception message and arbitrary stack text',async()=>{
  const secret='private-content-must-not-appear';const logs=[];const warn=console.warn;
  console.warn=(...args)=>logs.push(args.join(' '));
  try {
    const result=JSON.parse(await runGraph(JSON.stringify({runId:'r',sessionId:'s',userText:secret,historyJson:'[]',toolsJson:'[]',nowDate:'2026-11-01'}),{
      isCancelled(){return false},execute(){assert.fail('no tools')},async complete(){const error=new Error(secret+' TextEncoder');error.stack='Error: '+secret+'\n at safeFrame (generated.js:1:2)\n'+secret;throw error;}
    }));
    assert.equal(result.status,'error');assert.ok(logs.join().includes('phase=model'));assert.ok(!logs.join().includes(secret));
  }finally{console.warn=warn}
});
