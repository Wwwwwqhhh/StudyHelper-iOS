import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {createHash} from 'node:crypto';
import {stripTypeScriptTypes} from 'node:module';
const root=new URL('../',import.meta.url);

const originalHash='2104850cb72de4be12792c98eb34b43e945712a638d0c11a117fe5a43c2abfe8';
test('homework connection screen preserves verified loading with the approved login entry',async()=>{
 const current=await readFile(new URL('entry/src/main/ets/screens/ChaoxingConnectionScreen.ets',root),'utf8');
 assert.equal(createHash('sha256').update(current.replaceAll('\r\n','\n')).digest('hex'),originalHash);
});
const source=(await Promise.all(['ChaoxingHomeworkService','ChaoxingWebSession'].map(async name=>(await readFile(new URL('entry/src/main/ets/services/'+name+'.ets',root),'utf8')).replace(/^import .*;\r?\n/gm,'')))).join('\n');
const {ChaoxingWebSessionReader}=await import('data:text/javascript;base64,'+Buffer.from(stripTypeScriptTypes(source,{mode:'transform'})).toString('base64'));
test('wrong-question reader accepts legacy space and course pages without requiring uid',async()=>{
 let page,script;const loads=[];
 const reader=new ChaoxingWebSessionReader({load(url){loads.push(url)},loading:()=>false,cancelled:()=>false,connected(){},async evaluate(value){script=value;return JSON.stringify(page)}},true);
 page={kind:'space',account:'',next:'https://mooc1.chaoxing.com/visit/interaction'};
 assert.equal((await reader.read('https://i.mooc.chaoxing.com','space')).kind,'space');
 page={kind:'courses',account:'901',items:[],total:0};
 assert.equal((await reader.read('https://mooc1.chaoxing.com/visit/interaction','courses')).account,'901');
 assert.equal(reader.accountId(),'901');assert.equal(loads.length,2);
 assert.doesNotMatch(script,/data-site-verification/,'legacy successful pages must not be vetoed by broad form probes');
});
test('legacy reader returns a ready page after one evaluation and makes no extra navigation',async()=>{
 const calls=[];const reader=new ChaoxingWebSessionReader({load(url){calls.push('load')},loading:()=>false,cancelled:()=>false,connected(){},async evaluate(script){calls.push('evaluate');return JSON.stringify({kind:'works',items:[],total:0,next:''})}});
 await reader.read('https://mooc1.chaoxing.com/work/list','works');assert.deepEqual(calls,['load','evaluate']);
});
