import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { stripTypeScriptTypes } from 'node:module';
import { createServer } from 'node:http';

let sequence = 0;
async function moduleFrom(file, prefix) {
  const source = (await readFile(new URL('../entry/src/main/ets/services/' + file, import.meta.url), 'utf8')).replace(/^import .*;\r?\n/gm, '');
  return import('data:text/javascript;base64,' + Buffer.from(prefix + '\n' + source + '\n// test instance ' + sequence++).toString('base64'));
}
test('Android local bridge correlates replies and serializes PCM into base64', async () => {
  let handler, registrations = 0;
  const calls = [];
  globalThis.__speechBridge = { createBridge(name) { assert.equal(name, 'StudyHelperLocalSpeech'); return {
    async registerMethod(value) { registrations++; handler = value.method; },
    async callMethod(method, id, ...args) {
      calls.push([method, ...args]);
      handler(id, true, method === 'open' ? 'handle' : method === 'accept' ? '大学物理' : '');
    }
  }; } };
  const api = await moduleFrom('AndroidLocalSpeech.js', `const bridge=globalThis.__speechBridge;
    const util={Base64Helper:class { encodeToStringSync(bytes) { return Buffer.from(bytes).toString('base64'); } }};`);
  await api.localBackend.prepare('/private/model');
  assert.equal(await api.localBackend.open('/private/model'), 'handle');
  assert.equal(await api.localBackend.accept('handle', new Uint8Array([0, 128, 255, 127]), true), '大学物理');
  await api.localBackend.close('handle');
  await api.localBackend.release();
  assert.deepEqual(calls, [['prepare', '/private/model'], ['open', '/private/model'],
    ['accept', 'handle', 'AID/fw==', true], ['close', 'handle'], ['releaseModel']]);
  assert.equal(registrations, 1);
  handler('unknown', true, 'stale');
});

test('Harmony local backend preserves only the PCM view bytes when calling NAPI', async () => {
  const calls = [];
  globalThis.__localSpeech = { async prepare(path) { calls.push(['prepare', path]); }, async release() { calls.push(['release']); },
    async open(path) { return path; }, async accept(...args) { calls.push(args); return '结果'; }, async close() {} };
  const api = await moduleFrom('HarmonyLocalSpeech.js', 'const localSpeech=globalThis.__localSpeech;');
  assert.equal(await api.localBackend.open('/model'), '/model');
  const data = new Uint8Array([99, 0, 1, 2, 3, 99]);
  assert.equal(await api.localBackend.accept('one', data.subarray(1, 5), true), '结果');
  assert.deepEqual([...new Uint8Array(calls[0][1])], [0, 1, 2, 3]);
  assert.equal(calls[0][2], true);
  await api.localBackend.prepare('/model');
  await api.localBackend.release();
  assert.deepEqual(calls.slice(1), [['prepare', '/model'], ['release']]);
});

test('Android local bridge rejects a native initialization failure', async () => {
  let handler;
  globalThis.__speechBridge = { createBridge() { return {
    async registerMethod(value) { handler = value.method; },
    async callMethod(method, id) { handler(id, false, '模型不可用'); }
  }; } };
  const api = await moduleFrom('AndroidLocalSpeech.js', 'const bridge=globalThis.__speechBridge; const util={};');
  await assert.rejects(() => api.localBackend.open('/model'), /模型不可用/);
});
test('cloud transport sends one real multipart HTTP request with WAV bytes and JSON response', async t => {
  const protocol = (await readFile(new URL('../entry/src/main/ets/services/SpeechProtocol.ets', import.meta.url), 'utf8')).replace(/^import .*;\r?\n/gm, '');
  const transport = (await readFile(new URL('../entry/src/main/ets/services/SpeechCloudTransport.ets', import.meta.url), 'utf8')).replace(/^import .*;\r?\n/gm, '');
  let requests = 0;
  const server = createServer(async (req, res) => {
    requests++;
    const body = Buffer.concat(await Array.fromAsync(req));
    if (req.url.endsWith('/chat/completions')) {
      assert.equal(req.headers.authorization, 'Bearer anonymous-only');
      assert.match(req.headers['content-type'], /^application\/json/);
      const data = JSON.parse(body);
      assert.equal(data.model, req.url === '/v2/chat/completions' ? 'relay-audio-model' : 'qwen3-asr-flash');
      assert.equal(data.stream, false);
      assert.equal(data.messages[0].content[0].type, 'input_audio');
      const uri = data.messages[0].content[0].input_audio.data;
      assert.ok(uri.startsWith('data:audio/wav;base64,'));
      assert.ok(Buffer.from(uri.split(',')[1], 'base64').subarray(0, 4).equals(Buffer.from('RIFF')));
      res.writeHead(200, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify({ choices: [{ message: { content: '千问转写结果' } }] }));
      return;
    }
    assert.ok(['/v1/audio/transcriptions', '/asr'].includes(req.url));
    assert.equal(req.headers.authorization, 'Bearer anonymous-only');
    assert.match(req.headers['content-type'], /^multipart\/form-data; boundary=/);
    assert.ok(body.includes(Buffer.from('RIFF')));
    assert.ok(body.includes(Buffer.from('name="model"')));
    assert.ok(body.includes(Buffer.from('fixture-model')));
    assert.ok(body.includes(Buffer.from([0, 128, 255, 127])));
    res.writeHead(200, { 'Content-Type': 'application/json' }); res.end(JSON.stringify({ text: '匿名转写结果' }));
  });
  await new Promise(r => server.listen(0, '127.0.0.1', r));
  t.after(() => new Promise(r => server.close(r)));
  globalThis.__speechHttp = {
    RequestMethod: { POST: 'POST' }, HttpDataType: { STRING: 'string' },
    createHttp() {
      const abort = new AbortController();
      return { destroy() { abort.abort(); }, async request(url, options) {
        if (url.startsWith('https://')) {
          assert.match(url, /^https:\/\/(?:cn-beijing\.)?maas\.qianwenaiapi\.com\/compatible-mode\/v1\/chat\/completions$/);
          url = 'http://127.0.0.1:' + server.address().port + new URL(url).pathname;
        }
        const res = await fetch(url, { method: options.method, headers: options.header, body: options.extraData, signal: abort.signal });
        return { responseCode: res.status, result: await res.text() };
      } };
    }
  };
  const api = await import('data:text/javascript;base64,' + Buffer.from('const http=globalThis.__speechHttp; const util={Base64Helper: class { encodeToStringSync(bytes) { return Buffer.from(bytes).toString("base64"); } }};\n' +
    stripTypeScriptTypes(protocol + '\n' + transport, { mode: 'transform' })).toString('base64'));
  const client = new api.SpeechCloudTransport();
  const wav = api.speechWav([new Uint8Array([0, 128, 255, 127]).buffer]);
  assert.equal(await client.transcribe({ url: 'http://127.0.0.1:' + server.address().port + '/v1/audio/transcriptions', model: 'fixture-model' }, 'anonymous-only', wav), '匿名转写结果');
  assert.equal(await client.transcribe({ url: 'https://maas.qianwenaiapi.com/compatible-mode/v1/chat/completions', model: 'qwen3-asr-flash' }, 'anonymous-only', wav), '千问转写结果');
  const beijingBase = 'https://cn-beijing.maas.qianwenaiapi.com/compatible-mode/v1';
  const beijingEndpoint = beijingBase + '/chat/completions';
  assert.equal(await client.transcribe({ url: beijingEndpoint, model: 'qwen3-asr-flash' }, 'anonymous-only', wav), '千问转写结果');
  const relay = 'http://127.0.0.1:' + server.address().port;
  assert.equal(await client.transcribe({ url: relay + '/asr', model: 'fixture-model' }, 'anonymous-only', wav), '匿名转写结果');
  assert.equal(await client.transcribe({ url: relay + '/v2/chat/completions', model: 'relay-audio-model' },
    'anonymous-only', wav), '千问转写结果');
  assert.equal(requests, 5);
});
