import assert from 'node:assert/strict';
import test from 'node:test';
import { readFile, writeFile } from 'node:fs/promises';
import { execFileSync } from 'node:child_process';
test('runtime is reproducible and checked in without unresolved Node imports',async()=>{
  const run=(args=[])=>execFileSync(process.execPath,['scripts/build-agent-runtime.mjs',...args],{cwd:new URL('..',import.meta.url),encoding:'utf8'});
  const paths=['agent-runtime.js','runtime-adapter.js','agent-runtime.d.ts','runtime-adapter.d.ts'].map(name=>new URL('../entry/src/main/ets/agent/generated/'+name,import.meta.url));
  paths.push(new URL('../entry/src/main/resources/rawfile/agent-runtime-licenses.txt',import.meta.url));
  run(['--check']);const before=await Promise.all(paths.map(path=>readFile(path,'utf8')));
  run();assert.deepEqual(await Promise.all(paths.map(path=>readFile(path,'utf8'))),before);run(['--check']);
  const first=before[0];
  assert.doesNotMatch(first,/^\s*(?:import\s*\(|import\s+.*from\s*)["']node:/m);assert.ok(first.includes('runGraph'));assert.doesNotMatch(first,/\.local[/\\]agent-framework-probe/);
  const declaration=paths[2];
  try {
    await writeFile(declaration,before[2]+'export declare const stale: boolean;\n');
    assert.throws(()=>run(['--check']),/Generated output differs: agent-runtime.d.ts/);
  } finally {await writeFile(declaration,before[2]);}
  run(['--check']);
});
