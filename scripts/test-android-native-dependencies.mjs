import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
const api=await import('./prepare-android-native-dependencies.mjs').catch(e=>{if(e.code==='ERR_MODULE_NOT_FOUND')return {};throw e});
function elf(machine){const b=Buffer.alloc(32);b.write('\x7fELF');b[5]=1;b.writeUInt16LE(machine,18);return b}
function fixture(){
 const root=fs.mkdtempSync(path.join(os.tmpdir(),'studyhelper-native-'));const sdk=path.join(root,'sdk'),source=path.join(root,'ets'),output=path.join(root,'libs');
 const entries=[{module:'ohos.data.preferences',library:{android:['lib/data/arch_type/libdata_preferences.so']},deps:{android:['engine/xml']}},
 {module:'ohos.file.hash',library:{android:['lib/file/arch_type/libfile_hash.so']},deps:{android:[]}},
 {module:'ohos.data.relationalStore',library:{android:['lib/data/arch_type/libdata_relationalstore.so']},deps:{android:[]}}];
 const engine=[{module:'engine/arkui',library:{android:['lib/arch_type/libarkui_android.so','lib/adapter.jar']}},
 {module:'engine/xml',library:{android:['lib/arch_type/libxml.so']},deps:{android:['engine/arkui']}}];
 function write(file,content){fs.mkdirSync(path.dirname(file),{recursive:true});fs.writeFileSync(file,content)}
 write(path.join(sdk,'plugins/api/apiConfig.json'),JSON.stringify(entries));write(path.join(sdk,'engine/apiConfig.json'),JSON.stringify(engine));
 for(const [arch,machine] of [['android-arm-release',40],['android-arm64-release',183],['android-x86_64',62]]){
  for(const [folder,name] of [['plugins/api/lib/data','libdata_preferences.so'],['plugins/api/lib/file','libfile_hash.so'],['plugins/api/lib/data','libdata_relationalstore.so'],['engine/lib','libarkui_android.so'],['engine/lib','libxml.so']])write(path.join(sdk,folder,arch,name),elf(machine));
 }
 write(path.join(sdk,'engine/lib/adapter.jar'),'jar');
 write(path.join(source,'store.ets'),"import preferences from '@ohos.data.preferences';\nimport hash from '@ohos.file.hash';\nimport db from '@ohos.data.relationalStore';");
 return {root,sdk,source,output,write,close(){fs.rmSync(root,{recursive:true,force:true})}};
}
test('all ABI outputs recover actual source imports and transitive dependencies without compiler incremental metadata',()=>{
 assert.equal(typeof api.prepareAndroidNativeDependencies,'function');const h=fixture();try{
  api.prepareAndroidNativeDependencies({sdk:h.sdk,source:h.source,output:h.output,abis:['armeabi-v7a','arm64-v8a','x86_64']});
  for(const [abi,machine] of [['armeabi-v7a',40],['arm64-v8a',183],['x86_64',62]])for(const name of ['libdata_preferences.so','libfile_hash.so','libdata_relationalstore.so','libarkui_android.so','libxml.so'])assert.equal(fs.readFileSync(path.join(h.output,abi,name)).readUInt16LE(18),machine);
  assert.equal(fs.readFileSync(path.join(h.output,'adapter.jar'),'utf8'),'jar');
 }finally{h.close()}
});
test('an incremental build restores deleted libraries and a target switch does not remove another architecture',()=>{
 const h=fixture();try{
  api.prepareAndroidNativeDependencies({...h,abis:['arm64-v8a']});
  api.prepareAndroidNativeDependencies({...h,abis:['x86_64']});
  fs.unlinkSync(path.join(h.output,'x86_64/libfile_hash.so'));
  api.prepareAndroidNativeDependencies({...h,abis:['x86_64']});
  assert.equal(fs.readFileSync(path.join(h.output,'x86_64/libfile_hash.so')).readUInt16LE(18),62);
  assert.equal(fs.readFileSync(path.join(h.output,'arm64-v8a/libfile_hash.so')).readUInt16LE(18),183);
 }finally{h.close()}
});
test('new native imports are collected without cleaning or copying a stale dependency list',()=>{
 const h=fixture();try{
  h.write(path.join(h.source,'store.ets'),"import hash from '@ohos.file.hash';");api.prepareAndroidNativeDependencies({...h,abis:['arm64-v8a']});
  assert.equal(fs.existsSync(path.join(h.output,'arm64-v8a/libdata_preferences.so')),false);
  h.write(path.join(h.source,'new.ets'),"import preferences from '@ohos.data.preferences';");api.prepareAndroidNativeDependencies({...h,abis:['arm64-v8a']});
  assert.equal(fs.existsSync(path.join(h.output,'arm64-v8a/libdata_preferences.so')),true);
 }finally{h.close()}
});
test('an incomplete SDK fails with the actual missing source file and never copies a different ABI as a fallback',()=>{
 const h=fixture();try{
  fs.unlinkSync(path.join(h.sdk,'plugins/api/lib/file/android-x86_64/libfile_hash.so'));
  assert.throws(()=>api.prepareAndroidNativeDependencies({...h,abis:['x86_64']}),/android-x86_64.*libfile_hash/);
  assert.equal(fs.existsSync(path.join(h.output,'x86_64/libfile_hash.so')),false);
 }finally{h.close()}
});

test('named kit imports resolve through the Harmony SDK mapping without packaging every unrelated kit symbol',()=>{
 const h=fixture();try{
  const kits=path.join(h.root,'kits');h.write(path.join(h.source,'store.ets'),"import { preferences as saved } from '@kit.TestKit';");
  h.write(path.join(kits,'@kit.TestKit.json'),JSON.stringify({symbols:{preferences:{source:'@ohos.data.preferences.d.ts'},unrelated:{source:'@ohos.file.hash.d.ts'}}}));
  api.prepareAndroidNativeDependencies({...h,kits,abis:['arm64-v8a']});
  assert.equal(fs.existsSync(path.join(h.output,'arm64-v8a/libdata_preferences.so')),true);
  assert.equal(fs.existsSync(path.join(h.output,'arm64-v8a/libfile_hash.so')),false);
 }finally{h.close()}
});
