import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {createHash} from 'node:crypto';
const expected={
  "entry/src/main/ets/screens/ChaoxingConnectionScreen.ets": "2104850cb72de4be12792c98eb34b43e945712a638d0c11a117fe5a43c2abfe8",
  "entry/src/main/ets/services/ChaoxingHomeworkService.ets": "c7580400941fa2fc538790179e53ec3bb8aedd54fc344d0bf6b1f5531a06a839",
  "entry/src/main/ets/services/MobileWebUserAgent.ets": "9dbade5278dc6d5aa28d8c8a5889379f78f92838afaa5dbfd8d465470f619acf",
  "tools/agent-runtime/src/homework-graph.mjs": "1ba5e860a8b496031a49cad51242195f1de6f256c1a045c25fe9a0a15f54c9d6",
  "tools/agent-runtime/src/homework-agent.mjs": "309f611055ca7aef25fe46ade4da302949a5448ea233dd01ff092daae03377b8",
  "scripts/test-chaoxing-startup.mjs": "0e829b698bbe6a8b3b0a28795a321f4ff5499a567c11b4f7709ef443a1baf4df"
};

for(const [file,hash] of Object.entries(expected))test('preserve verified homework implementation and approved login entry: '+file,async()=>{const text=await readFile(new URL('../'+file,import.meta.url),'utf8');assert.equal(createHash('sha256').update(text.replaceAll('\r\n','\n')).digest('hex'),hash)});
