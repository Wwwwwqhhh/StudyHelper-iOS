import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';

const architectures={
  'armeabi-v7a':{directory:'android-arm-release',machine:40},
  'arm64-v8a':{directory:'android-arm64-release',machine:183},
  'x86_64':{directory:'android-x86_64',machine:62}
};
function nativeImports(directory,modules,kits,kitCache=new Map()){
  for(const item of fs.readdirSync(directory,{withFileTypes:true})){
    const file=path.join(directory,item.name);
    if(item.isDirectory())nativeImports(file,modules,kits,kitCache);
    else if(/\.(ets|ts|js)$/.test(item.name)){
      const source=fs.readFileSync(file,'utf8');
      for(const match of source.matchAll(/\b(?:from\s*|import\s*)['"]@(ohos\.[^'"]+)['"]/g))modules.add(match[1]);
      for(const match of source.matchAll(/\b(?:import|export)\s*(?:type\s*)?\{([^}]+)\}\s*from\s*['"](@kit\.[^'"]+)['"]/g)){
        if(!kits)throw Error('HarmonyOS kit mapping directory is required for '+match[2]);
        if(!kitCache.has(match[2]))kitCache.set(match[2],JSON.parse(fs.readFileSync(path.join(kits,match[2]+'.json'),'utf8')).symbols);
        const symbols=kitCache.get(match[2]);
        for(const binding of match[1].split(',')){
          const name=binding.trim().replace(/^type\s+/,'').split(/\s+as\s+/)[0];if(!name)continue;
          if(!symbols[name]?.source)throw Error('HarmonyOS kit mapping is missing '+match[2]+':'+name);
          modules.add(symbols[name].source.replace(/^@/,'').replace(/\.d\.(?:ts|ets)$/, ''));
        }
      }
    }
  }
}
// ACE's incremental module_collection.json may contain only recompiled files.
// Recover native dependencies from the full maintained source tree and the installed SDK's own dependency graph.
export function prepareAndroidNativeDependencies({sdk,source,output,abis,kits}){
  const metadata=new Map();
  for(const folder of ['engine','plugins/api','plugins/component']){
    const file=path.join(sdk,folder,'apiConfig.json');
    if(!fs.existsSync(file)){if(folder==='engine')throw Error('ArkUI-X SDK metadata missing: '+file);continue}
    for(const entry of JSON.parse(fs.readFileSync(file,'utf8')))metadata.set(entry.module,{...entry,root:path.join(sdk,folder)});
  }
  const imports=new Set(['engine/arkui']);nativeImports(source,imports,kits);
  const modules=new Set();
  function visit(name,required=false){
    if(modules.has(name))return;
    const entry=metadata.get(name);
    // Harmony-only APIs have no Android SDK mapping and remain handled by ACE's platform validation.
    if(!entry){if(required)throw Error('ArkUI-X SDK dependency is missing: '+name);return}
    modules.add(name);for(const dependency of entry.deps?.android||[])visit(dependency,true);
  }
  for(const name of imports)visit(name,name==='engine/arkui');
  const files=new Map();
  for(const abi of abis){
    const arch=architectures[abi];if(!arch)throw Error('Unsupported Android ABI: '+abi);
    for(const name of modules){
      const entry=metadata.get(name);
      for(const relative of entry.library?.android||[]){
        const original=path.join(entry.root,relative.replaceAll('arch_type',arch.directory));
        if(!fs.existsSync(original)||!fs.statSync(original).size)throw Error('ArkUI-X SDK library is missing: '+original);
        if(relative.endsWith('.so')){
          const header=Buffer.alloc(20),fd=fs.openSync(original,'r');try{fs.readSync(fd,header,0,20,0)}finally{fs.closeSync(fd)}
          if(header.toString('binary',0,4)!=='\x7fELF'||header[5]!==1||header.readUInt16LE(18)!==arch.machine)throw Error('Wrong Android ABI for '+abi+': '+original);
        }
        const destination=path.join(output,relative.endsWith('.so')?abi:'',path.basename(relative));
        const prior=files.get(destination);if(prior&&prior!==original)throw Error('Conflicting SDK library: '+destination);
        files.set(destination,original);
      }
    }
  }
  let copied=0;
  for(const [destination,original] of files){
    if(fs.existsSync(destination)&&fs.statSync(destination).size===fs.statSync(original).size&&fs.readFileSync(destination).equals(fs.readFileSync(original)))continue;
    fs.mkdirSync(path.dirname(destination),{recursive:true});fs.copyFileSync(original,destination);copied++;
  }
  return {modules:modules.size,files:files.size,copied};
}
if(process.argv[1]&&path.resolve(process.argv[1])===fileURLToPath(import.meta.url)){
  try{
    const args=Object.fromEntries(Array.from({length:(process.argv.length-2)/2},(_,i)=>[process.argv[2+i*2],process.argv[3+i*2]]));
    for(const key of ['--sdk','--source','--output','--abis'])if(!args[key])throw Error('Missing '+key);
    const result=prepareAndroidNativeDependencies({sdk:args['--sdk'],source:args['--source'],output:args['--output'],abis:args['--abis'].split(','),kits:args['--kits']});
    console.log(`ArkUI-X native dependencies ready: ${result.modules} modules, ${result.files} files, ${result.copied} restored.`);
  }catch(error){console.error(error.message);process.exitCode=1}
}
