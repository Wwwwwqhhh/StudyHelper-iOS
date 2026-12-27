import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {stripTypeScriptTypes} from 'node:module';
import vm from 'node:vm';

// Exercise the actual ArkTS compiler output, not a copy of the settings logic.
// Requires a local HarmonyOS build; a fresh checkout without build artifacts skips these native binding checks.
const compiled=new URL('../entry/build/default/cache/default/default@CompileArkTS/esmodule/debug/entry/src/main/ets/screens/SettingsScreen.ts',import.meta.url);
const code=await readFile(compiled,'utf8').catch(e=>{if(e.code==='ENOENT')return '';throw e});
function screen(initialBusy){
 let observer;const buttons=new Map();let currentButton;
 class Property {
  constructor(value){this.value=value;this.subscribers=new Set()}
  get(){if(observer)this.subscribers.add(observer);return this.value}
  set(value){if(this.value===value)return;this.value=value;for(const run of [...this.subscribers])run()}
  reset(value){this.set(value)}
 }
 class View {
  finalizeConstruction(){}
  observeComponentCreation2(callback){const run=()=>{const previous=observer;observer=run;try{callback(0,true)}finally{observer=previous}};run()}
  ifElseBranchUpdateFunction(_id,run){run()}
  static create(){}
 }
 const noop=()=>{};
 const primitive=new Proxy({}, {get:()=>noop});
 const Button=new Proxy({
  createWithChild(){currentButton={enabled:true,opacity:1}},
  createWithLabel(){currentButton={enabled:true,opacity:1}},
  id(id){buttons.set(id,currentButton)},enabled(value){currentButton.enabled=value},opacity(value){currentButton.opacity=value},onClick(action){currentButton.action=action}
 },{get:(target,key)=>target[key]||noop});
 const context=vm.createContext({ViewPU:View,SynchedPropertySimpleOneWayPU:Property,
  Button,Row:primitive,Column:primitive,Stack:primitive,Scroll:primitive,Image:primitive,Text:primitive,If:primitive,
  ButtonType:{Normal:0},HorizontalAlign:{Start:0},FontWeight:{Medium:0,Bold:1},StudyColors:{},ChaoxingIcon:View});
 vm.runInContext(stripTypeScriptTypes(code.replace(/^import .*;\r?\n/gm,'').replace('export class SettingsScreen','class SettingsScreen'),{mode:'transform'})+'\nglobalThis.Screen=SettingsScreen;',context);
 const opened=[];const clicks=[];
 const open=name=>event=>{opened.push(name);clicks.push(event)};
 const instance=new context.Screen(undefined,{busy:initialBusy,chaoxingStatus:-1,
  onConnectChaoxing:open('chaoxing'),onEditTimes:open('times'),onConfigureAI:open('ai'),
  onConfigureTools:open('tools'),onConfigureSpeech:open('speech')});instance.initialRender();
 return {buttons,opened,clicks,update(busy){instance.updateStateVars({busy,chaoxingStatus:1})},click(id,event){const button=buttons.get(id);if(button.enabled)button.action(event)}};
}
const ids=['settings-chaoxing','settings-course-times','settings-ai-connection','settings-ai-tools','settings-speech'];
test('all settings entries recover after returning while a model conversation is saving',{skip:!code&&'Build HarmonyOS first'},()=>{
 const ui=screen(true);for(const id of ids)assert.equal(ui.buttons.get(id).enabled,false);
 ui.update(false);
 const click={windowX:132,windowY:294};
 for(const id of ids){assert.equal(ui.buttons.get(id).enabled,true,id+' must recover');assert.equal(ui.buttons.get(id).opacity,1);ui.click(id,click)}
 assert.deepEqual(ui.opened,['chaoxing','times','ai','tools','speech']);
 assert.deepEqual(ui.clicks,ids.map(()=>click));
});
test('repeated configuration retains temporary write protection and releases every entry afterwards',{skip:!code&&'Build HarmonyOS first'},()=>{
 const ui=screen(false);
 for(let round=0;round<3;round++){
  ui.update(true);for(const id of ids){assert.equal(ui.buttons.get(id).enabled,false);assert.equal(ui.buttons.get(id).opacity,0.5)}
  ui.update(false);for(const id of ids)assert.equal(ui.buttons.get(id).enabled,true);
  ui.click('settings-chaoxing');ui.click('settings-ai-connection');
 }
 assert.deepEqual(ui.opened,['chaoxing','ai','chaoxing','ai','chaoxing','ai']);
});
