import assert from 'node:assert/strict';
import test from 'node:test';
import { readFile } from 'node:fs/promises';
import { stripTypeScriptTypes } from 'node:module';

const root = new URL('../entry/src/main/ets/services/', import.meta.url);
const moduleText = await readFile(new URL('LocalSpeechSession.js', root), 'utf8');
const { createLocalSpeech, createLocalSpeechRuntime } = await import('data:text/javascript;base64,' + Buffer.from(moduleText).toString('base64'));
const turn = () => new Promise(resolve => setImmediate(resolve));
const defer = () => { let resolve; const promise = new Promise(r => resolve = r); return { promise, resolve }; };

test('local recognition batches PCM in order, drains the tail and produces one final result', async () => {
  const calls = [], events = [];
  const backend = {
    async open(dir) { calls.push(['open', dir]); return 'session'; },
    async accept(handle, bytes, final) { calls.push([handle, [...bytes], final]); return final ? '数据结构作业' : '数据结构'; },
    async close(handle) { calls.push(['close', handle]); }
  };
  const session = createLocalSpeech(backend, '/private/model');
  assert.equal(session.requiresPcm, true);
  await session.start('one', e => events.push(e));
  session.write(new Uint8Array(3200).fill(1));
  await turn(); assert.equal(calls.length, 1);
  session.write(new Uint8Array(3200).fill(2));
  session.write(new Uint8Array([3, 4]));
  await session.finish();
  assert.equal(calls[1][1].length, 6400);
  assert.equal(calls[1][1][3199], 1); assert.equal(calls[1][1][3200], 2);
  assert.deepEqual(calls[2], ['session', [3, 4], true]);
  assert.deepEqual(events, [{ state: 'partial', text: '数据结构' }, { state: 'result', text: '数据结构作业' }]);
  session.cancel(); await turn(); assert.deepEqual(calls.at(-1), ['close', 'session']);
});

test('cancel during model loading releases the late handle and produces no results', async () => {
  const opening = defer(), closed = [], events = [];
  const session = createLocalSpeech({ open: () => opening.promise, async close(h) { closed.push(h); }, async accept() { assert.fail('cancelled'); } }, '/model');
  const started = session.start('one', e => events.push(e));
  session.cancel(); opening.resolve('late'); await started;
  assert.deepEqual(closed, ['late']); assert.deepEqual(events, []);
});

test('cancel during decoding suppresses stale text and releases after the worker completes', async () => {
  const decoding = defer(), closed = [], events = [];
  const session = createLocalSpeech({ async open() { return 'one'; }, accept: () => decoding.promise, async close(h) { closed.push(h); } }, '/model');
  await session.start('one', e => events.push(e));
  session.write(new Uint8Array(6400)); await turn(); session.cancel();
  assert.deepEqual(closed, []);
  decoding.resolve('不应进入草稿'); await turn();
  assert.deepEqual(events, []); assert.deepEqual(closed, ['one']);
});

test('a slow decoder has bounded PCM backlog and emits one error', async () => {
  const decoding = defer(), events = [];
  const session = createLocalSpeech({ async open() { return 'one'; }, accept: () => decoding.promise, async close() {} }, '/model');
  await session.start('one', e => events.push(e));
  for (let i = 0; i < 25; ++i) session.write(new Uint8Array(6400));
  await turn();
  assert.equal(events.filter(e => e.state === 'error').length, 1);
  session.cancel(); decoding.resolve(''); await turn();
});


test('preparation is shared while pending and consecutive recordings open fresh streams on the same model', async () => {
  const prepared = defer(), calls = [], events = [];
  let loaded = false, loads = 0, streams = 0;
  const runtime = createLocalSpeechRuntime({
    async prepare() { calls.push('prepare'); await prepared.promise; loaded = true; loads++; },
    async open() { if (!loaded) { loaded = true; loads++; } return 'stream-' + (++streams); },
    async accept(handle, _bytes, final) { return final ? handle : ''; },
    async close(handle) { calls.push('close ' + handle); },
    async release() { calls.push('release'); loaded = false; }
  });
  const first = runtime.prepare('/model');
  assert.equal(first, runtime.prepare('/model'));
  const one = runtime.createSession('/model');
  const starting = one.start('one', event => events.push(event));
  await turn();
  assert.deepEqual(calls, ['prepare']);
  prepared.resolve(); await first; await starting;
  await one.finish(); one.cancel(); await turn();
  const two = runtime.createSession('/model');
  await two.start('two', event => events.push(event));
  await two.finish(); two.cancel(); await turn();
  assert.equal(loads, 1);
  assert.deepEqual(events.map(event => event.text), ['stream-1', 'stream-2']);
  assert.ok(calls.includes('close stream-1') && calls.includes('close stream-2'));
  await runtime.release();
  assert.equal(loaded, false);
});

test('leaving during preparation releases the model after loading and prevents an old session from opening', async () => {
  const loading = defer(), calls = [];
  const runtime = createLocalSpeechRuntime({
    async prepare() { calls.push('prepare'); await loading.promise; calls.push('loaded'); },
    async open() { calls.push('open'); return 'handle'; },
    async release() { calls.push('release'); }
  });
  const preparing = runtime.prepare('/model');
  const old = runtime.createSession('/model');
  await turn();
  const released = runtime.release();
  loading.resolve();
  await preparing; await released;
  await assert.rejects(old.start('old', () => {}), /已取消/);
  assert.deepEqual(calls, ['prepare', 'loaded', 'release']);
});

test('a failed preload is retryable by the next recording', async () => {
  let prepared = false;
  const runtime = createLocalSpeechRuntime({
    async prepare() { throw Error('load failed'); },
    async open() { prepared = true; return 'session'; },
    async close() {}, async release() {}
  });
  await assert.rejects(runtime.prepare('/model'), /load failed/);
  const session = runtime.createSession('/model');
  await session.start('retry', () => {});
  assert.equal(prepared, true);
  session.cancel(); await turn();
  await runtime.release();
});

async function storeHarness(options = {}) {
  const files = new Map(), downloads = [], removedTasks = [];
  let current;
  const fs = {
    async access(path) { return files.has(path); }, async mkdir(path) { files.set(path, { size: 0 }); },
    async stat(path) { if (!files.has(path)) throw Error('ENOENT'); return files.get(path); },
    async readText(path) { if (!files.has(path)) throw Error('ENOENT'); return files.get(path).text; },
    async unlink(path) { files.delete(path); }, async rename(a, b) { files.set(b, files.get(a)); files.delete(a); },
    async open(path, mode) { if (!files.has(path) || (mode & 4)) files.set(path, { size: 0, text: '' }); return { fd: path }; },
    async write(fd, text) { files.set(fd, { size: text.length, text }); }, async fsync() {}, async close() {},
    writeSync(fd, buffer) { const previous = files.get(fd); files.set(fd, { size: previous.size + buffer.byteLength }); return buffer.byteLength; },
    truncateSync(fd, size) { files.set(fd, { size }); },
    OpenMode: { CREATE: 1, READ_WRITE: 2, TRUNC: 4, APPEND: 8 }
  };
  const hashes = new Map([
    ['encoder.int8.onnx', '81a70226a8934e6ed92aa1d4fc486b428b5398e2f2619ed4897b7294cab90e9a'],
    ['decoder.int8.onnx', 'f3cca9f77bb9d93c8fcbfb63ae617b6b1ee96818df3aa3b151c40658fe38594f'],
    ['tokens.txt', '59aba8873a2ed1e122c25fee421e25f283b63290efbde85c1f01a853d83cb6e6']
  ]);
  const sizes = new Map([['encoder.int8.onnx', 165462184], ['decoder.int8.onnx', 71664561], ['tokens.txt', 75756]]);
  const http = { RequestMethod: { GET: 'GET', HEAD: 'HEAD' }, createHttp() {
    const callbacks = {}; let name = '';
    const connection = { on(type, fn) { callbacks[type] = fn; }, off(type) { delete callbacks[type]; },
      destroy() { removedTasks.push(name); },
      async request(url, request) {
        assert.equal(request.method, 'HEAD');
        name = url.split('/').at(-1);
        if (options.headUnavailable && url.startsWith('https://mirror.invalid/')) {
          return { responseCode: 503, header: {} };
        }
        return { responseCode: 200, header: { 'Content-Length': String(sizes.get(name)) } };
      },
      async requestInStream(url, request) {
        name = url.split('/').at(-1); downloads.push({ url, request }); current = { callbacks, name };
        if (options.respond) return options.respond({ url, request, callbacks, name, sizes, index: downloads.length });
        if (!options.manual) setImmediate(() => {
          callbacks.headersReceive?.({});
          callbacks.dataReceive?.({ byteLength: sizes.get(name), slice(start) { return { byteLength: this.byteLength - start }; } }); callbacks.dataEnd?.();
        });
        return options.status || 200;
      }
    };
    return connection;
  }};
  const hash = { async hash(path) { return (typeof options.corrupt === 'function' ? options.corrupt(downloads.length) : options.corrupt) ?
    '0'.repeat(64) : hashes.get(path.split('/').at(-1).replace('.part', '')).toUpperCase(); } };
  const source = (await Promise.all(['LocalSpeechModel.ets', 'LocalSpeechModelStore.ets'].map(async name =>
    (await readFile(new URL(name, root), 'utf8')).replace(/^import[\s\S]*?;\r?\n/gm, '')))).join('\n');
  const text = stripTypeScriptTypes(source, { mode: 'transform' }) + '\nexport const testStore = new LocalSpeechModelStore();';
  const factory = new Function('fs', 'hash', 'http', text.replace(/^export /gm, '') + '\nreturn { testStore, LocalSpeechModelStore, LOCAL_SPEECH_FILES, validLocalSpeechFile };');
  return { ...factory(fs, hash, http), files, downloads, removedTasks, current: () => current, context: { filesDir: '/private' } };
}

test('model downloads verify every file and keep completed download files intact', async () => {
  const h = await storeHarness();
  assert.equal(await h.testStore.ready(h.context), false);
  await assert.rejects(() => h.testStore.requireReady(h.context), /先.*下载/);
  const states = []; h.testStore.observe(s => states.push(s.phase));
  const first = h.testStore.download(h.context), second = h.testStore.download(h.context);
  assert.equal(first, second); await first;
  assert.equal(h.downloads.length, 3); assert.equal(h.removedTasks.length, 3);
  assert.equal(await h.testStore.ready(h.context), true);
  assert.equal(states.at(-1), 'ready'); assert.ok(states.includes('verifying'));
  await h.testStore.download(h.context); assert.equal(h.downloads.length, 3);
  h.files.delete('/private/paraformer-streaming-int8-8e40c43-v1/decoder.int8.onnx');
  assert.equal(await h.testStore.ready(h.context), false);
});

test('bad model hashes never activate a partial installation', async () => {
  const h = await storeHarness({ corrupt: true }), states = [];
  h.testStore.observe(s => states.push(s)); await h.testStore.download(h.context);
  assert.equal(await h.testStore.ready(h.context), false);
  assert.match(states.at(-1).error, /校验失败/);
  assert.equal([...h.files.keys()].some(p => p.endsWith('.verified') || p.endsWith('.part')), false);
});

test('download cancellation stops the active task and never activates a model', async () => {
  const h = await storeHarness({ manual: true }), states = [];
  h.testStore.observe(s => states.push(s)); const downloading = h.testStore.download(h.context);
  await turn(); h.testStore.cancel(); await downloading;
  assert.ok(h.removedTasks.length > 0);
  assert.equal(await h.testStore.ready(h.context), false); assert.match(states.at(-1).error, /取消/);
  assert.equal([...h.files.keys()].some(p => p.endsWith('.verified')), false);
});

test('an interrupted unverified model file cannot bypass the download prerequisite', async () => {
  const h = await storeHarness();
  for (const file of h.LOCAL_SPEECH_FILES) h.files.set('/private/paraformer-streaming-int8-8e40c43-v1/' + file.name, { size: file.size });
  assert.equal(await h.testStore.ready(h.context), false);
  assert.equal(h.validLocalSpeechFile(h.LOCAL_SPEECH_FILES[0], 1, h.LOCAL_SPEECH_FILES[0].sha256), false);
});

test('HTTP failures close the stream and leave no usable model', async () => {
  const h = await storeHarness({ status: 404 }), states = [];
  h.testStore.observe(s => states.push(s)); await h.testStore.download(h.context);
  assert.equal(await h.testStore.ready(h.context), false);
  assert.match(states.at(-1).error, /下载服务暂不可用/);
  assert.equal([...h.files.values()].some(file => file.size > 0), false);
  assert.equal(h.downloads.length, 4);
  assert.ok(h.downloads.some(item => item.url.startsWith('https://hf-mirror.com/')));
  assert.ok(h.downloads.some(item => item.url.startsWith('https://huggingface.co/')));
});

const partialPath = '/private/paraformer-streaming-int8-8e40c43-v1/encoder.int8.onnx.part';
const virtualBytes = length => ({ byteLength: length, slice(start) { return virtualBytes(length - start); } });
function serveModel({ request, callbacks, name, sizes }, ignoreRange = false) {
  const offset = ignoreRange ? 0 : Number(request.header.Range.match(/=(\d+)/)[1]);
  setImmediate(() => {
    callbacks.headersReceive?.(offset ? { 'Content-Range': `bytes ${offset}-${sizes.get(name)-1}/${sizes.get(name)}` } : {});
    callbacks.dataReceive?.(virtualBytes(sizes.get(name)-offset)); callbacks.dataEnd?.();
  });
  return offset ? 206 : 200;
}

test('cancelled model bytes survive and next download resumes from the saved offset', async () => {
  const h = await storeHarness({ manual: true });
  const download = h.testStore.download(h.context); await turn();
  h.current().callbacks.headersReceive({});
  h.current().callbacks.dataReceive(virtualBytes(1024));
  h.testStore.cancel(); await download;
  assert.equal(h.files.get(partialPath).size, 1024);
  const next = h.testStore.download(h.context); await turn();
  assert.equal(h.downloads.at(-1).request.header.Range, 'bytes=1024-');
  h.testStore.cancel(); await next;
});

for (const ignoreRange of [false, true]) test(`existing partial download handles ${ignoreRange?'ignored Range with full restart':'206 continuation'} safely`, async () => {
  const h = await storeHarness({ respond: info => serveModel(info, ignoreRange) });
  h.files.set(partialPath, { size: 2048 });
  await h.testStore.download(h.context);
  assert.equal(await h.testStore.ready(h.context), true);
  assert.equal(h.downloads[0].request.header.Range, 'bytes=2048-');
  assert.equal(h.files.get(partialPath.replace('.part','')).size, 165462184);
});

test('network error switches source and resumes the last saved bytes', async () => {
  const h = await storeHarness({ respond: info => {
    if (info.index !== 1) return serveModel(info);
    info.callbacks.headersReceive({}); info.callbacks.dataReceive(virtualBytes(4096));
    throw Error('connection lost');
  }});
  await h.testStore.download(h.context);
  assert.equal(await h.testStore.ready(h.context), true);
  assert.equal(h.downloads[1].request.header.Range, 'bytes=4096-');
  assert.notEqual(new URL(h.downloads[0].url).host, new URL(h.downloads[1].url).host);
});

test('invalid Content-Range never appends an unrelated range to a partial file', async () => {
  const h = await storeHarness({ respond: info => {
    if (info.index !== 1) return serveModel(info);
    setImmediate(() => {
      info.callbacks.headersReceive?.({ 'Content-Range': `bytes 0-${info.sizes.get(info.name)-1}/${info.sizes.get(info.name)}` });
      info.callbacks.dataReceive?.(virtualBytes(100)); info.callbacks.dataEnd?.();
    });
    return 206;
  }});
  h.files.set(partialPath, { size: 2048 });
  await h.testStore.download(h.context);
  assert.equal(h.downloads[1].request.header.Range, 'bytes=2048-');
  assert.equal(await h.testStore.ready(h.context), true);
});

test('sustained slow transfers switch source while preserving progress', async t => {
  t.mock.timers.enable({ apis: ['Date', 'setTimeout', 'setInterval'], now: 0 });
  const h = await storeHarness({ respond: info => {
    if (info.index !== 1) return serveModel(info);
    info.callbacks.headersReceive({}); info.callbacks.dataReceive(virtualBytes(1024));
    return 200;
  }});
  const downloading = h.testStore.download(h.context); await turn();

  t.mock.timers.tick(10000);
  h.current().callbacks.dataReceive(virtualBytes(1024));
  t.mock.timers.tick(10000); await turn();
  t.mock.timers.tick(500); await turn();
  await downloading;
  assert.equal(h.downloads[1].request.header.Range, 'bytes=2048-');
  assert.equal(await h.testStore.ready(h.context), true);
});

test('cancel during retry backoff prevents further requests and retains the partial file', async t => {
  t.mock.timers.enable({ apis: ['setTimeout'] });
  const h = await storeHarness({ respond: info => {
    info.callbacks.headersReceive({}); info.callbacks.dataReceive(virtualBytes(1024));
    throw Error('network lost');
  }});
  const downloading = h.testStore.download(h.context); await turn();
  h.testStore.cancel(); await downloading;
  assert.equal(h.downloads.length, 1);
  assert.equal(h.files.get(partialPath).size, 1024);
});

test('checksum mismatch discards corrupt bytes and switches source with a clean request', async () => {
  const h = await storeHarness({ corrupt: count => count === 1, respond: serveModel });
  await h.testStore.download(h.context);
  assert.equal(h.downloads[1].request.header.Range, 'bytes=0-');
  assert.notEqual(new URL(h.downloads[0].url).host, new URL(h.downloads[1].url).host);
  assert.equal(await h.testStore.ready(h.context), true);
});

test('fully received temporary file is verified and installed without downloading it again', async () => {
  const h = await storeHarness({ respond: serveModel });
  h.files.set(partialPath, { size: 165462184 });
  await h.testStore.download(h.context);
  assert.equal(h.downloads.length, 2);
  assert.equal(await h.testStore.ready(h.context), true);
});

test('composer only preloads on the visible chat page and abandons preparation when it is hidden', async () => {
  const source = await readFile(new URL('../components/ChatComposer.ets', root), 'utf8');
  const methods = source.slice(source.indexOf('  private async prepareLocalModel()'), source.indexOf('  private speechActive()'));
  const code = stripTypeScriptTypes('class Composer {' + methods + '}', {mode:'transform'});
  let opens=0,releases=0,cancelled=0,checks=0,voiceOwnsModel=false;
  let readiness=async()=>true;
  const Composer = new Function('getAIStorageContext','readDefaultSpeechMode','localSpeechModelStore',
    'prepareLocalSpeech','releaseLocalSpeech','currentPlatform','voiceChatOwnsModel',code+';return Composer;')(
    value=>value,async()=>'system',
    {async ready(){checks++;return readiness()},directory(){return '/model'}},
    async()=>{opens++},async()=>{releases++},()=> 'harmony',()=>voiceOwnsModel);
  const composer=Object.assign(new Composer(),{active:false,alive:true,readOnly:false,generation:0,
    getUIContext:()=>({getHostContext:()=>({})}),cancelSpeech(){cancelled++}});
  await composer.prepareLocalModel();
  assert.equal(checks,0);
  composer.active=true;
  await composer.prepareLocalModel();
  assert.equal(opens,1);
  const gate=defer();readiness=()=>gate.promise;
  const pending=composer.prepareLocalModel();
  await turn();
  composer.active=false;composer.updateActivePage();
  gate.resolve(true);await pending;
  assert.equal(opens,1);
  assert.equal(releases,1);
  assert.equal(cancelled,1);
  voiceOwnsModel=true;composer.active=true;await composer.prepareLocalModel();composer.releaseModel();
  assert.equal(opens,1);assert.equal(releases,1);
});


test('narration downloads a bounded auxiliary file from the pinned source without touching recognition', async () => {
  const h = await storeHarness({ headUnavailable: true });
  const narration = new h.LocalSpeechModelStore({
    version: 'narration-fixture', sources: ['https://mirror.invalid/', 'https://publisher.invalid/revision/'],
    files: [{ name: 'tokens.txt', size: 100000, sha256: '' }],
    missingMessage: '缺少朗读模型'
  });
  await assert.rejects(narration.requireReady(h.context), /朗读模型/);
  await narration.download(h.context);
  assert.equal(h.downloads.length, 1);
  assert.equal(h.downloads[0].url, 'https://mirror.invalid/tokens.txt');
  assert.equal(await narration.requireReady(h.context), '/private/narration-fixture');
  assert.equal(await h.testStore.ready(h.context), false);
  const marker = h.files.get('/private/narration-fixture/tokens.txt.verified').text;
  assert.match(marker, /^75756:[0-9a-f]{64}$/);
});
