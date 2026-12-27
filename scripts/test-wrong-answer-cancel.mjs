import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { stripTypeScriptTypes } from 'node:module';
import vm from 'node:vm';

const source = (await readFile(new URL('../entry/src/main/ets/services/WrongQuestionAnalysisNative.ets', import.meta.url), 'utf8'))
  .replace(/^import .*;\r?\n/gm, '').replace(/^export /gm, '');
function harness() {
  const timers = new Map(), requests = []; let next = 0;
  const context = vm.createContext({
    aiConfigService: { getResult: () => ({ status: 'configured', config: {} }), getActiveProfile: () => ({ credentialId: 'test' }), getVersion: () => 1 },
    aiCredentialStore: { getKey: () => 'test-local-placeholder' }, NativeAIHttpTransport: class {},
    OpenAIChatService: class {
      constructor() { this.request = { cancelled: 0 }; requests.push(this.request); }
      complete() { return new Promise(resolve => { this.request.resolve = resolve; }); }
      cancel() { this.request.cancelled++; } // Native destroy need not settle the pending request.
    },
    wrongQuestionAnalysisMessages: () => [],
    setInterval(callback, delay) { assert.equal(delay, 50); timers.set(++next, callback); return next; },
    clearInterval(id) { timers.delete(id); }
  });
  vm.runInContext(stripTypeScriptTypes(source, { mode: 'transform' }) + '\nglobalThis.generate = generateWrongQuestionAnswer;', context);
  return { generate: context.generate, requests, timers, tick() { for (const callback of [...timers.values()]) callback(); } };
}
const input = { title: '题目', content: { text: '题干', images: [] }, answer: '', notes: '' };
test('cancelling answer generation destroys its request and returns even if native request never settles', async () => {
  const h = harness(); let cancelled = false;
  const pending = h.generate(input, () => cancelled);
  cancelled = true; h.tick();
  await assert.rejects(pending, /答案生成已取消/);
  assert.ok(h.requests[0].cancelled > 0); assert.equal(h.timers.size, 0);
});
test('cancelled answer task cannot cancel a newer task and all monitoring timers are released', async () => {
  const h = harness(); let cancelFirst = false;
  const first = h.generate(input, () => cancelFirst), second = h.generate(input, () => false);
  cancelFirst = true; h.tick(); await assert.rejects(first, /取消/);
  assert.equal(h.requests[1].cancelled, 0);
  h.requests[1].resolve({ status: 'success', text: '完整解答' });
  assert.equal(await second, '完整解答'); assert.equal(h.timers.size, 0);
});
test('an already stopped collection does not start an answer request', async () => {
  const h = harness(); await assert.rejects(h.generate(input, () => true), /取消/);
  assert.equal(h.requests.length, 0); assert.equal(h.timers.size, 0);
});
