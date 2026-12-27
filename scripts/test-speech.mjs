import assert from 'node:assert/strict';
import test from 'node:test';
import { readFile } from 'node:fs/promises';
import { stripTypeScriptTypes } from 'node:module';

const root = new URL('../entry/src/main/ets/', import.meta.url);
const source = (await Promise.all(['models/SpeechModels.ets', 'services/SpeechProtocol.ets',
  'services/SpeechOutputSettings.ets', 'services/SpeechOutputProtocol.ets', 'services/SpeechInputLevel.ets', 'services/SpeechSession.ets', 'services/SpeechLifecycle.ets'].map(async p =>
  (await readFile(new URL(p, root), 'utf8')).replace(/^import .*;\r?\n/gm, '')))).join('\n');
const api = await import('data:text/javascript;base64,' + Buffer.from(stripTypeScriptTypes(source, { mode: 'transform' })).toString('base64'));
const config = { url: 'https://fixture.invalid/v1', model: '匿名模型', credentialId: 'fixture' };
const deferred = () => { let resolve; const promise = new Promise(r => resolve = r); return { promise, resolve }; };
function harness(t, overrides = {}) {
  const calls = { permission: 0, system: 0, captures: 0, uploads: 0, stopped: 0 };
  let audio, event;
  const system = {
    requiresPcm: false, async start(id, listener) { event = listener; listener({ state: 'listening', text: '' }); },
    write() {}, async finish() {}, cancel() {}
  };
  const deps = {
    async permission() { calls.permission++; return true; },
    async system() { calls.system++; return system; },
    capture() { calls.captures++; return { async start(listener) { audio = listener; }, async stop() { calls.stopped++; } }; },
    cloud: { async transcribe(c, key, wav) { calls.uploads++; calls.wav = wav; return '今天有什么课？'; }, cancel() {} },
    ...overrides
  };
  const states = [], levels = [];
  const session = new api.SpeechSession(deps, s => states.push(s), level => levels.push(level));
  t.after(() => session.cancel());
  return { session, calls, states, levels, deps, system, audio: bytes => audio(bytes), event: value => event(value) };
}

test('custom transcription URL preserves all path segments and trailing slashes', () => {
  assert.equal(api.speechTranscriptionUrl(' https://host.invalid/v1/ '), 'https://host.invalid/v1/');
  assert.equal(api.speechTranscriptionUrl('http://127.0.0.1:18870/v1/audio/transcriptions/'), 'http://127.0.0.1:18870/v1/audio/transcriptions/');
  for (const url of ['file:///a', 'https://key@host/v1', 'https://host/v1?key=secret', 'https://host/#fragment', 'https://host/a\nb']) assert.throws(() => api.speechTranscriptionUrl(url));
  for (const model of ['', 'x\r\ninject', 'x"']) assert.throws(() => api.validateSpeechModel(model));
});

test('WAV and multipart preserve PCM bytes, Unicode model and final delimiter', () => {
  const pcm = new Uint8Array([0, 128, 255, 127]);
  const wav = api.speechWav([pcm.buffer]);
  const view = new DataView(wav);
  assert.equal(view.getUint32(24, true), 16000);
  assert.equal(view.getUint16(22, true), 1);
  assert.equal(view.getUint16(34, true), 16);
  assert.equal(view.getUint32(40, true), 4);
  assert.deepEqual(new Uint8Array(wav).slice(44), pcm);
  const body = Buffer.from(api.speechMultipart(config, wav, 'Boundary-123'));
  assert.ok(body.includes(Buffer.from('匿名模型')));
  assert.ok(body.includes(Buffer.from(wav)));
  assert.ok(body.toString().endsWith('\r\n--Boundary-123--\r\n'));
  assert.throws(() => api.speechWav([]));
  assert.throws(() => api.speechWav([new ArrayBuffer(3)]));
  assert.throws(() => api.speechWav([new ArrayBuffer(api.SPEECH_MAX_PCM_BYTES + 2)]));
});

test('transcript validation never presents private server error bodies', () => {
  for (const status of [401, 403]) {
    assert.throws(() => api.speechResponse(status, 'private gateway response'),
      error => error.message.includes('HTTP ' + status) && !error.message.includes('private gateway response'));
  }
  assert.equal(api.speechResponse(200, '{"text":"  中文转写  "}'), '中文转写');
  for (const [status, body] of [[401, 'secret'], [429, 'secret'], [500, 'secret'], [200, '<html>secret</html>'], [200, 'null'], [200, '{"text":2}']]) {
    assert.throws(() => api.speechResponse(status, body), e => !e.message.includes('secret'));
  }
});

test('appending speech preserves the original draft and rejects overflow instead of truncating', () => {
  assert.equal(api.appendSpeechDraft('原草稿', '语音'), '原草稿\n语音');
  assert.equal(api.appendSpeechDraft('', '  语音  '), '语音');
  assert.throws(() => api.appendSpeechDraft('x'.repeat(299), '语音'));
});

test('a chosen hotword replaces only the selected text and requires a nonempty valid selection', () => {
  const text = '😀大学物里，下节仍是大学物里。';
  assert.equal(api.replaceSpeechSelection(text, 6, 2, '大学物理'), '😀大学物理，下节仍是大学物里。');
  for (const range of [[2, 2], [-1, 4], [3, text.length + 1], [1.5, 4]]) {
    assert.throws(() => api.replaceSpeechSelection(text, ...range, '大学物理'), /选中/);
  }
  assert.throws(() => api.replaceSpeechSelection('课'.repeat(4000), 0, 1, '大学物理'), /4000/);
});

test('voice HTTP 404 reports a recognized error code without exposing the remote response', () => {
  assert.throws(() => api.speechResponse(404, '{"error":{"code":"model_not_found","message":"private upstream details"}}'),
    error => error.message.includes('模型不可用') && !error.message.includes('private'));
  assert.throws(() => api.speechResponse(404, '{"code":"WorkSpaceNotFound"}'), /工作空间不存在/);
  assert.throws(() => api.speechResponse(404, '<html>secret</html>'),
    error => error.message.includes('/audio/transcriptions') && !error.message.includes('secret'));
  assert.throws(() => api.speechResponse(404, '', true), /chat\/completions/);
  assert.throws(() => api.speechResponse(404, '<html>secret</html>', false, '/tools/asr'),
    error => error.message.includes('/tools/asr') && !error.message.includes('/audio/transcriptions') &&
      !error.message.includes('secret'));
  assert.throws(() => api.speechResponse(404, '', false, 'custom'),
    error => error.message.includes('自定义转写地址') && !error.message.includes('/audio/transcriptions'));
});

test('unconfigured cloud fails before permission or audio collection', async t => {
  const h = harness(t);
  await h.session.start('cloud', { url: '', model: '', credentialId: '' }, '');
  assert.equal(h.calls.permission, 0); assert.equal(h.calls.captures, 0); assert.equal(h.calls.uploads, 0);
  assert.equal(h.states.at(-1).phase, 'error');
});

test('an explicit cloud endpoint without a model asks for the model before recording', async t => {
  const h = harness(t);
  await h.session.start('cloud', { ...config, model: '' }, 'reused-test-key');
  assert.match(h.states.at(-1).error, /填写服务商的语音转写模型/);
  assert.equal(h.calls.permission, 0);
  assert.equal(h.calls.uploads, 0);
});

test('permission refusal does not start any recognizer, recorder or upload', async t => {
  const h = harness(t, { async permission() { return false; } });
  await h.session.start('cloud', config, 'anonymous');
  assert.equal(h.calls.captures, 0); assert.equal(h.calls.uploads, 0); assert.equal(h.calls.system, 0);
  assert.match(h.states.at(-1).error, /权限/);
});

test('closing while waiting for permission prevents a late permission grant from starting audio', async t => {
  const pending = deferred();
  const h = harness(t, { permission: () => pending.promise });
  const starting = h.session.start('cloud', config, 'anonymous');
  h.session.cancel(); pending.resolve(true); await starting;
  assert.equal(h.calls.captures, 0); assert.equal(h.calls.uploads, 0);
  assert.equal(h.states.at(-1).phase, 'idle');
});

test('system failure never falls back to cloud or retains a microphone capture', async t => {
  const h = harness(t, { async system() { throw Error('system unavailable'); } });
  await h.session.start('system', config, 'anonymous');
  assert.equal(h.calls.uploads, 0); assert.equal(h.calls.captures, 0);
  assert.equal(h.states.at(-1).phase, 'error');
});

test('tap-started Android speech continues after a pause and joins segments when stopped', async t => {
  const h = harness(t);
  await h.session.start('system', config, '', false);
  h.event({ state: 'recognizing', text: '' });
  assert.equal(h.states.at(-1).phase, 'listening');
  h.event({ state: 'result', text: '第一段' });
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(h.calls.system, 2);
  h.event({ state: 'silence', text: '没有检测到说话' });
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(h.calls.system, 3);
  assert.equal(h.states.at(-1).phase, 'listening');
  await h.session.finish();
  assert.equal(h.states.at(-1).phase, 'recognizing');
  h.event({ state: 'result', text: '第二段' });
  assert.equal(h.states.at(-1).phase, 'done');
  assert.equal(h.states.at(-1).text, '第一段 第二段');
});

test('partial results, natural end and final text are distinct; late callbacks are ignored', async t => {
  const h = harness(t);
  await h.session.start('system', config, '');
  h.event({ state: 'partial', text: '今天' });
  assert.equal(h.states.at(-1).phase, 'listening');
  h.event({ state: 'recognizing', text: '' });
  assert.equal(h.states.at(-1).phase, 'recognizing');
  h.event({ state: 'result', text: '今天有什么课' });
  assert.equal(h.states.at(-1).phase, 'done');
  h.event({ state: 'error', text: 'late' });
  assert.equal(h.states.at(-1).text, '今天有什么课');
  assert.equal(h.calls.uploads, 0);
});

test('cloud records only when selected and uploads once after stopping', async t => {
  const h = harness(t);
  h.deps.cloud.transcribe = async (...args) => {
    assert.equal(args.length, 3);
    assert.deepEqual(args[0], config);
    h.calls.uploads++;
    return '今天有什么课？';
  };
  await h.session.start('cloud', config, 'anonymous', true, ['数据结构', '大学物理']);
  h.audio(new Uint8Array([1, 0, 2, 0]).buffer);
  assert.equal(h.calls.uploads, 0); assert.equal(h.calls.system, 0);
  await Promise.all([h.session.finish(), h.session.finish()]);
  assert.equal(h.calls.uploads, 1); assert.equal(h.calls.stopped, 1);
  assert.equal(h.states.at(-1).text, '今天有什么课？');
});

test('cloud upload starts before recorder release, but the next recording waits for it', async t => {
  const release = deferred();
  const h = harness(t);
  const capture = h.deps.capture;
  h.deps.capture = () => {
    const recorder = capture();
    recorder.stop = () => release.promise;
    return recorder;
  };
  await h.session.start('cloud', config, 'anonymous');
  h.audio(new Uint8Array([1, 0, 2, 0]).buffer);
  const finishing = h.session.finish();
  assert.equal(h.calls.uploads, 1);
  h.audio(new Uint8Array([3, 0, 4, 0]).buffer);
  assert.deepEqual(new Uint8Array(h.calls.wav).slice(44), new Uint8Array([1, 0, 2, 0]));
  await finishing;
  const next = h.session.start('cloud', config, 'anonymous');
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(h.calls.captures, 1);
  release.resolve();
  await next;
  assert.equal(h.calls.captures, 2);
});

test('iOS cloud upload waits for explicit stop-tail handoff and rejects ordinary late audio', async t => {
  const release=deferred(),h=harness(t);let tail;
  const original=h.deps.capture;
  h.deps.capture=()=>Object.assign(original(),{drainsOnStop:true,stop:listener=>{tail=listener;return release.promise;}});
  await h.session.start('cloud',config,'anonymous');
  h.audio(new Uint8Array([1,0,2,0]).buffer);
  const finish=h.session.finish();assert.equal(h.calls.uploads,0);
  h.audio(new Uint8Array([99,0]).buffer);
  tail(new Uint8Array([3,0,4,0]).buffer);
  release.resolve();await finish;
  assert.deepEqual([...new Uint8Array(h.calls.wav).slice(44)],[1,0,2,0,3,0,4,0]);
  assert.equal(h.calls.uploads,1);
});

test('iOS local stop hands tail PCM to the model before requesting its final result', async t => {
  const h=harness(t),writes=[];h.system.requiresPcm=true;
  h.system.write=bytes=>writes.push([...bytes]);
  h.system.finish=async()=>{assert.equal(writes.length,1);h.event({state:'result',text:'尾部也已识别'});};
  const original=h.deps.capture;
  h.deps.capture=()=>Object.assign(original(),{drainsOnStop:true,async stop(tail){tail?.(new Uint8Array([3,0]).buffer);}});
  await h.session.start('system',config,'');
  h.audio(new Uint8Array([1,0,2,0]).buffer);
  await h.session.finish();
  assert.deepEqual(writes[0].slice(0,6),[1,0,2,0,3,0]);assert.equal(writes[0].length,640);
  assert.equal(h.states.at(-1).phase,'done');assert.equal(h.states.at(-1).text,'尾部也已识别');
});

test('cancelling an upload prevents a late cloud response from changing text', async t => {
  const response = deferred();
  const h = harness(t, { cloud: { transcribe: () => response.promise, cancel() {} } });
  await h.session.start('cloud', config, 'anonymous'); h.audio(new ArrayBuffer(4));
  const finishing = h.session.finish(); await Promise.resolve();
  h.session.cancel(); response.resolve('late'); await finishing;
  assert.equal(h.states.at(-1).phase, 'idle'); assert.equal(h.states.at(-1).text, '');
});

test('recording limit stops automatically and uploads bounded PCM only once', async t => {
  const h = harness(t);
  await h.session.start('cloud', config, 'anonymous');
  h.audio(new ArrayBuffer(api.SPEECH_MAX_PCM_BYTES + 1280));
  await new Promise(r => setImmediate(r));
  assert.equal(h.calls.uploads, 1); assert.equal(h.calls.wav.byteLength, api.SPEECH_MAX_PCM_BYTES + 44);
});

test('Harmony PCM is split into padded 640-byte frames and capture stops before finish', async t => {
  const frames = [];
  const h = harness(t);
  h.system.requiresPcm = true;
  h.system.write = bytes => frames.push(bytes);
  h.system.finish = async () => { assert.equal(h.calls.stopped, 1); h.event({ state: 'result', text: '中文' }); };
  await h.session.start('system', config, '');
  h.audio(new Uint8Array(1000).fill(42).buffer);
  assert.equal(frames.length, 0);
  await h.session.finish();
  assert.deepEqual(frames.map(f => f.byteLength), [640, 640]);
  assert.deepEqual(frames[1].slice(0, 360), new Uint8Array(360).fill(42));
  assert.deepEqual(frames[1].slice(360), new Uint8Array(280));
  assert.equal(h.states.at(-1).text, '中文');
  assert.equal(h.calls.uploads, 0);
});

test('background cancellation ownership cannot be removed by an old view', () => {
  let old = 0, current = 0;
  const unregisterOld = api.registerSpeechCancellation(() => old++);
  const unregisterNew = api.registerSpeechCancellation(() => current++);
  unregisterOld(); api.cancelActiveSpeech(); unregisterNew(); api.cancelActiveSpeech();
  assert.equal(old, 0); assert.equal(current, 1);
});

test('local cumulative snapshots and corrections are visible before recording finishes', async t => {
  const h = harness(t);
  h.system.requiresPcm = true;
  await h.session.start('system', config, '');
  h.event({ state: 'partial', text: '今天有大学无理' });
  assert.equal(h.states.at(-1).phase, 'listening');
  assert.equal(h.states.at(-1).text, '今天有大学无理');
  h.event({ state: 'partial', text: '今天有大学物理，下午交实验报告' });
  assert.equal(h.states.at(-1).text, '今天有大学物理，下午交实验报告');
  assert.equal(h.states.some(s => s.phase === 'done'), false);
  h.session.cancel(); h.event({ state: 'partial', text: '迟到的文字' });
  assert.equal(h.states.at(-1).text, '');
});

test('manual cloud recording leaves the transcript empty until the cloud responds', async t => {
  const h = harness(t), response = deferred();
  h.deps.cloud.transcribe = async () => { h.calls.uploads++; return await response.promise; };
  await h.session.start('cloud', config, 'anonymous', false);
  assert.deepEqual(h.levels, []);
  h.audio(new Uint8Array(640).fill(42).buffer);
  assert.ok(h.levels[0] > 0);
  assert.equal(h.calls.system, 0);
  assert.equal(h.states.at(-1).text, '');
  assert.equal(h.states.at(-1).phase, 'listening');
  assert.equal(h.calls.uploads, 0);
  const finishing = h.session.finish(); await new Promise(resolve => setImmediate(resolve));
  assert.equal(h.calls.uploads, 1);
  assert.equal(h.levels.at(-1), -1);
  assert.equal(h.states.at(-1).phase, 'recognizing');
  assert.equal(h.states.at(-1).text, '');
  response.resolve('数据结构作业明天提交'); await finishing;
  assert.equal(h.states.at(-1).phase, 'done');
  assert.equal(h.states.at(-1).text, '数据结构作业明天提交');
});

test('local recording reports quiet and loud input without altering the live transcript', async t => {
  const h = harness(t);
  h.system.requiresPcm = true;
  await h.session.start('system', config, '', false);
  h.audio(new Int16Array(320).buffer);
  assert.deepEqual(h.levels, [0]);
  h.audio(new Int16Array(320).fill(16000).buffer);
  assert.deepEqual(h.levels, [0]);
  h.audio(new Int16Array(352).fill(16000).buffer);
  assert.deepEqual(h.levels, [0, 7]);
  h.event({ state: 'partial', text: '保留实时文字' });
  assert.equal(h.states.at(-1).text, '保留实时文字');
  h.session.cancel();
  h.audio(new Int16Array(672).fill(16000).buffer);
  assert.deepEqual(h.levels, [0, 7, -1]);
});

test('input meter draws mirrored squares and keeps one faint square per side during silence', async () => {
  const source = await readFile(new URL('components/SpeechInputMeter.ets', root), 'utf8');
  assert.match(source, /hitTestBehavior\(HitTestMode\.None\)/);
  const constants = source.slice(source.indexOf('const DOT_PITCH'), source.indexOf('// Keep high-frequency'));
  const drawMethod = source.slice(source.indexOf('  private draw()'), source.indexOf('  build()'));
  const fixture = `const SPEECH_INPUT_LEVEL_COLUMNS = 7;
    ${constants}
    export class Meter { ${drawMethod} }`;
  const { Meter } = await import('data:text/javascript;base64,' +
    Buffer.from(stripTypeScriptTypes(fixture, { mode: 'transform' })).toString('base64'));
  const meter = new Meter();
  const squares = [];
  meter.pen = {
    clearRect() {},
    beginPath() {}, fill() {},
    rect(x, y, width, height) { squares.push({ x, y, width, height, color: this.fillStyle }); }
  };
  meter.canvasWidth = 340;
  meter.canvasHeight = 25;
  meter.history = { levels: [0, 7] };
  meter.draw();
  assert.equal(squares.length, 16);
  assert.equal(squares[0].color, 'rgba(59, 132, 105, 0.07)');
  assert.equal(squares[2].color, 'rgba(59, 132, 105, 0.15)');
  for (let i = 0; i < squares.length; i += 2) {
    const [left, right] = squares.slice(i, i + 2);
    assert.ok(Math.abs(left.x + right.x + left.width - meter.canvasWidth) < 1e-8);
    assert.equal(left.y, right.y);
  }
  assert.equal(new Set(squares.slice(2).map(square => square.y)).size, 1);
});

test('background cleanup releases a prepared model even when no microphone session is active', () => {
  let prepared=0,released=0;
  const unregister=api.registerSpeechPreparation(()=>{prepared++},()=>{released++});
  try {
    api.prepareActiveSpeech();
    assert.equal(prepared,1);
    assert.equal(api.cancelActiveSpeech(),false);
    assert.equal(released,1);
  } finally {unregister();}
  api.prepareActiveSpeech();
  api.cancelActiveSpeech();
  assert.equal(prepared,1);
  assert.equal(released,1);
});


const composerSource = await readFile(new URL('components/ChatComposer.ets', root), 'utf8');
const composerMethods = ['onSpeechState', 'appendTranscript', 'revealSpeechDraftTail', 'useInterruptedTranscript'].map(name => {
  const start = composerSource.indexOf('  private ' + name + '(');
  assert.ok(start >= 0, name);
  return composerSource.slice(start, composerSource.indexOf('\n  private ', start + 1));
}).join('\n');
const { InterruptedComposer } = await import('data:text/javascript;base64,' + Buffer.from(stripTypeScriptTypes(
  'const appendSpeechDraft = ' + api.appendSpeechDraft.toString() + ';\nexport class InterruptedComposer {\n' +
  composerMethods + '\n}', { mode: 'transform' })).toString('base64'));
function interruptedComposer() {
  const view = new InterruptedComposer();
  Object.assign(view, { alive: true, inputText: '原有草稿', pendingTranscript: '', liveTranscript: '',
    busy: false, thinking: false, readOnly: false, active:true, generation:0, draftCursorRevision:0,
    controller:{caretPosition(){}}, speechActive: () => false });
  return view;
}

test('speech fill reveals the new end only after the text update and never steals a later user selection',async()=>{
 const view=interruptedComposer(),positions=[];view.controller={caretPosition:p=>positions.push(p)};
 view.inputText='已有草稿\n'.repeat(12);view.pendingTranscript='最后一行识别文字';view.appendTranscript();
 const end=view.inputText.length;assert.equal(view.selectionStart,end);assert.equal(view.selectionEnd,end);assert.deepEqual(positions,[]);
 await new Promise(r=>setTimeout(r,80));assert.deepEqual(positions,[end]);
 view.pendingTranscript='下一段';view.appendTranscript();view.draftCursorRevision++;
 await new Promise(r=>setTimeout(r,80));assert.deepEqual(positions,[end]);
 view.pendingTranscript='迟到段落';view.appendTranscript();view.conversationId='other';
 await new Promise(r=>setTimeout(r,80));assert.deepEqual(positions,[end]);
});
test('local failure keeps partial text until explicitly accepted and appends it exactly once', async t => {
  const view = interruptedComposer(), h = harness(t);
  h.system.requiresPcm = true;
  await h.session.start('system', config, '');
  h.event({ state: 'partial', text: '大学物理实验报告' });
  view.onSpeechState(h.states.at(-1));
  h.event({ state: 'error', text: '本地识别处理不及时' });
  view.onSpeechState(h.states.at(-1));
  assert.equal(view.phase, 'error');
  assert.equal(view.inputText, '原有草稿');
  assert.equal(view.liveTranscript, '大学物理实验报告');
  assert.equal(h.states.some(s => s.phase === 'done'), false);
  view.useInterruptedTranscript();
  assert.equal(view.inputText, '原有草稿\n大学物理实验报告');
  assert.match(view.notice, /后续内容可能缺失/);
  assert.equal(view.phase, 'error');
  view.useInterruptedTranscript();
  assert.equal(view.inputText, '原有草稿\n大学物理实验报告');
});

test('interrupted transcript over the draft limit stays editable without replacing the draft', () => {
  const view = interruptedComposer();
  view.inputText = '原'.repeat(299);
  view.onSpeechState({ phase: 'error', text: '保留文字', error: '解码失败', seconds: 2 });
  view.useInterruptedTranscript();
  assert.equal(view.inputText, '原'.repeat(299));
  assert.equal(view.pendingTranscript, '保留文字');
  assert.equal(view.liveTranscript, '');
  view.inputText = '精简后的草稿';
  view.appendTranscript();
  assert.equal(view.inputText, '精简后的草稿\n保留文字');
  assert.equal(view.pendingTranscript, '');
});

test('empty failure and read-only composer cannot append interrupted text', () => {
  const view = interruptedComposer();
  view.onSpeechState({ phase: 'error', text: '', error: '未识别到文字', seconds: 0 });
  view.useInterruptedTranscript();
  assert.equal(view.inputText, '原有草稿');
  view.liveTranscript = '已有文字'; view.readOnly = true;
  view.useInterruptedTranscript();
  assert.equal(view.liveTranscript, '已有文字');
  assert.equal(view.pendingTranscript, '');
});

test('speech URLs use the supplied path verbatim, including URLs formerly rewritten', () => {
  for (const url of [
    'https://tokendance.space/gateway/v1', 'https://relay.invalid', 'https://relay.invalid/api/v2',
    'https://relay.invalid/asr', 'https://relay.invalid/tts/',
    'https://relay.invalid/v1/chat/completions', 'https://relay.invalid/v1/audio/transcriptions',
    'https://cn-beijing.maas.qianwenaiapi.com/compatible-mode/v1'
  ]) {
    assert.equal(api.speechTranscriptionUrl(url), url);
    assert.equal(api.speechOutputUrl(url), url);
  }
  assert.equal(api.isChatAudioSpeechEndpoint('https://relay.invalid/v1/chat/completions/'), true);
});

test('independent cloud reading settings resolve without loading speech recognition', async () => {
  const { request, ...settings } = await api.resolveSpeechOutput({}, {
    url: ' https://relay.invalid/v2/audio/speech/ ', model: 'tts-model', key: 'tts-key', voice: 'nova'
  });
  assert.deepEqual(settings, { url: 'https://relay.invalid/v2/audio/speech/', model: 'tts-model', key: 'tts-key', voice: 'nova' });
  assert.equal(request.encoding, 'binary');
});

test('native tools/asr uploads WAV using only the file form field', () => {
  for (const url of ['https://tokendance.space/gateway/deepseek/v1/tools/asr', 'https://api.deepseek.com/v1/tools/asr']) {
    assert.equal(api.speechTranscriptionUrl(url), url);
    const wav = api.speechWav([new Uint8Array([0, 128, 255, 127]).buffer]);
    const multipart = Buffer.from(api.speechMultipart({ ...config, url, model: 'deepseek-asr' }, wav, 'fixture'));
    assert.deepEqual([...multipart.toString('latin1').matchAll(/; name="([^"]+)"/g)].map(match => match[1]),
      ['file']);
    assert.ok(multipart.includes(Buffer.from(wav)));
    assert.equal(api.speechResponse(200, '{"request_id":"fixture","text":"transcribed","duration_ms":3200}'),
      'transcribed');
  }
});

test('cloud reading requires its own explicit URL even when a key and model are present', async () => {
  await assert.rejects(api.resolveSpeechOutput({}, {
    url: ' ', model: 'tts-model', key: 'tts-key', voice: ''
  }), /完整的 HTTPS 朗读接口地址/);
});


test('speech JSON escaping, typed rate and response paths work independently of model and URL', () => {
  const text = '引号 "、反斜线 \\、换行\n和 {{model}}';
  const template = '{"items":[{"content":"{{text}}"}],"rate":"{{rate}}","id":"{{model}}"}';
  assert.deepEqual(JSON.parse(api.speechOutputBody(template, 'some/alias', '', text, 1.25)),
    { items: [{ content: text }], rate: 1.25, id: 'some/alias' });
  assert.throws(() => api.speechOutputBody('{"{{text}}":1}', '', '', 'text', 1), /完整的 JSON 值/);
  assert.throws(() => api.speechOutputBody('{"content":"prefix {{text}}"}', '', '', 'text', 1), /完整的 JSON 值/);
  assert.throws(() => api.speechOutputBody('{"content":"{{text}}","voice":"{{voice}}"}', '', '', 'text', 1), /音色 ID/);
  assert.equal(api.speechOutputAudioField('{"items":[{"audio":"ok"}]}', 'items[0].audio'), 'ok');
  assert.throws(() => api.speechOutputAudioField('{"items":[{"audio":"ok"}]}', 'items[0].audio.extra'), /未在配置/);
  assert.throws(() => api.speechOutputAudioField('{"items":[{"audio":"ok"}]}', 'items[1].audio'), /未在配置/);
  assert.equal(api.speechOutputDownloadUrl('http://cdn.example/file.wav?Signature=a%2Bb'),
    'https://cdn.example/file.wav?Signature=a%2Bb');
  assert.throws(() => api.speechOutputDownloadUrl('https://user@cdn.example/file.wav'), /下载链接无效/);
  const request = api.normalizeSpeechOutputRequest({ auth: 'header', keyHeader: 'x-api-key',
    template, encoding: 'base64', audioPath: 'items[0].audio' });
  assert.deepEqual(api.speechOutputHeaders(request, 'fixture-key'),
    {'Content-Type':'application/json','x-api-key':'fixture-key'});
  assert.throws(() => api.normalizeSpeechOutputRequest({ ...request, keyHeader:'host' }), /密钥请求头/);
});
