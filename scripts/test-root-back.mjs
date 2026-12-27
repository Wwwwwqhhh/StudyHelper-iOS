import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {stripTypeScriptTypes} from 'node:module';
const root=await readFile(new URL('../entry/src/main/ets/services/RootBackService.ets',import.meta.url),'utf8');
const page=await readFile(new URL('../entry/src/main/ets/pages/Index.ets',import.meta.url),'utf8');
const start=page.indexOf('  onBackPress(): boolean {');
const method=page.slice(start,page.indexOf('\n  switchTab(',start));
const prefix=`let now=1000;export function clock(value){now=value}const Date={now:()=>now};
const cancelActiveSpeech=()=>false;const currentPlatform=()=> 'android';
export const voicePauses=[];const pauseVisibleVoiceChat=()=>voicePauses.push(true);const prepareActiveSpeech=()=>{};
export const backgrounds=[];const backgroundStudyHelper=async()=>{backgrounds.push('background')};const getAIStorageContext=x=>x;
export class Page { constructor(){this.rootBack=new RootBackService();this.selectedTab=3;this.sheet='';this.completionStage='';this.courseImporting=false;this.deletionKind='';this.notices=[];this.wrongQuestionBack=undefined;}
showNotice(value){this.notices.push(value)}getUIContext(){return {getHostContext(){return {filesDir:'/private'}}}}`;
const api=await import('data:text/javascript;base64,'+Buffer.from(stripTypeScriptTypes(root+'\n'+prefix+'\n'+method+'\n}',{mode:'transform'})).toString('base64'));

test('actual Index back handler prompts then backgrounds from every main tab',()=>{
 for(const tab of [1,2,3,4]){
 const p=new api.Page();p.selectedTab=tab;api.clock(1000);const before=api.backgrounds.length;const paused=api.voicePauses.length;
 assert.equal(p.onBackPress(),true);assert.deepEqual(p.notices,['再次点击以退出应用']);assert.equal(p.selectedTab,tab);assert.equal(api.voicePauses.length,paused);
 api.clock(2500);p.onBackPress();assert.equal(api.backgrounds.length,before+1);assert.equal(api.voicePauses.length,paused+1);
 }
});
test('actual Index delegates wrong-question child and settings back before considering background',()=>{
 const p=new api.Page();p.selectedTab=4;let backs=0;p.wrongQuestionBack=()=>{backs++;return true};const before=api.backgrounds.length;
 api.clock(1000);p.onBackPress();api.clock(1200);p.onBackPress();assert.equal(backs,2);assert.equal(api.backgrounds.length,before);assert.deepEqual(p.notices,[]);
 p.sheet='ai-tools';p.onBackPress();assert.equal(p.sheet,'settings');assert.equal(backs,2);
});
