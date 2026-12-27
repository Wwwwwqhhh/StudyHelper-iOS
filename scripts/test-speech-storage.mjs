import test from 'node:test';
import assert from 'node:assert/strict';
import * as disk from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { stripTypeScriptTypes } from 'node:module';

const handles = new Map(), vaults = new Map();
const failure = { at: '' };
function fail(stage) { if (failure.at === stage) throw Error('Injected storage failure'); }
const fs = {
  OpenMode: { CREATE: 1, READ_WRITE: 2, TRUNC: 4 },
  async access(path) { fail('access'); try { await disk.access(path); return true; } catch { return false; } },
  async readText(path) { const text = await disk.readFile(path, 'utf8'); return failure.at === 'verify' && path.endsWith('.tmp') ? text.slice(0, -1) : text; },
  async open(path) { const handle = await disk.open(path, 'w+'); handles.set(handle.fd, handle); return { fd: handle.fd }; },
  async write(fd, text) { return (await handles.get(fd).write(Buffer.from(text))).bytesWritten; },
  async fsync(fd) { fail('fsync'); await handles.get(fd).sync(); },
  async close(file) { const handle = handles.get(file.fd); handles.delete(file.fd); await handle.close(); },
  async rename(from, to) { fail('rename'); await disk.rename(from, to); }
};
const preferences = { getPreferences(context) {
  fail('preferences-open');
  if (!vaults.has(context.filesDir)) vaults.set(context.filesDir, new Map());
  const vault = vaults.get(context.filesDir);
  return Promise.resolve({
    async get(id, fallback) { fail('preferences-get'); return vault.get(id) ?? fallback; },
    async put(id, key) { fail('preferences-put'); vault.set(id, key); },
    async delete(id) { vault.delete(id); }, async flush() { fail('credential-flush'); }
  });
} };
let activeProfile, chatKey;
const aiConfigService = { getActiveProfile: () => activeProfile };
const aiCredentialStore = { getKey: id => id === 'chat' ? chatKey : undefined };
globalThis.__speechStorageTest = { fs, preferences, aiConfigService, aiCredentialStore };
const sources = await Promise.all(['services/SpeechProtocol.ets', 'services/SpeechConfigStore.ets', 'services/SpeechOutputSettings.ets', 'services/SpeechOutputProtocol.ets',
  'services/SpeechHotwords.ets', 'services/SpeechHotwordStore.ets', 'services/SpeechRecordingPreferences.ets'].map(async p =>
  (await disk.readFile(new URL('../entry/src/main/ets/' + p, import.meta.url), 'utf8')).replace(/^import .*;\r?\n/gm, '')));
const { SpeechConfigStore, speechConfigStore, readSpeechOutputSettings, saveSpeechOutputSettings, resolveSpeechOutput, readSpeechHotwords, saveSpeechHotwords, activeSpeechHotwords,
  normalizeSpeechHotwords, readDefaultSpeechMode, saveDefaultSpeechMode } = await import('data:text/javascript;base64,' + Buffer.from('const {fs,preferences,aiConfigService,aiCredentialStore}=globalThis.__speechStorageTest;\n' +
  stripTypeScriptTypes(sources.join('\n'), { mode: 'transform' })).toString('base64'));
async function harness(t) {
  failure.at = '';
  const dir = await disk.mkdtemp(join(tmpdir(), 'speech-settings-'));
  t.after(async () => { failure.at = ''; vaults.delete(dir); await disk.rm(dir, { recursive: true, force: true }); });
  const store = new SpeechConfigStore(); await store.initialize({ filesDir: dir });
  return { dir, store };
}
test('cloud narration requires its own URL and only reuses same-origin credentials', async t => {
  const { dir } = await harness(t);
  const context = { filesDir: dir };
  await speechConfigStore.initialize(context);
  await speechConfigStore.save('https://voice.invalid/v1', 'asr', 'test-asr-key');
  const settings = { url: 'https://voice.invalid/v1/audio/speech', model: 'tts', key: '', voice: '' };
  await assert.rejects(saveSpeechOutputSettings(context, { ...settings, url: '' }), /完整的 HTTPS 朗读接口地址/);
  await saveSpeechOutputSettings(context, settings);
  const stored = await readSpeechOutputSettings(context);
  assert.equal(stored.key, '');
  assert.equal(stored.request.encoding, 'binary');
  const { request, ...resolved } = await resolveSpeechOutput(context, settings);
  assert.equal(request.encoding, 'binary');
  assert.deepEqual(resolved, {
    url: 'https://voice.invalid/v1/audio/speech', model: 'tts', key: 'test-asr-key', voice: 'alloy'
  });
  const custom = { ...settings, url: 'https://other.invalid/tts', voice: 'test-voice' };
  await assert.rejects(resolveSpeechOutput(context, custom), /API Key/);
  await saveSpeechOutputSettings(context, { ...custom, key: 'test-tts-key' });
  assert.equal((await resolveSpeechOutput(context, await readSpeechOutputSettings(context))).key, 'test-tts-key');
  assert.equal(speechConfigStore.getEffectiveConfig().model, 'asr');
  assert.equal(await speechConfigStore.getKey(), 'test-asr-key');
  await assert.rejects(resolveSpeechOutput(context, { ...custom, url: 'http://other.invalid/tts' }), /HTTPS/);
  await speechConfigStore.save('https://cn-beijing.maas.qianwenaiapi.com/compatible-mode/v1', 'qwen3-asr-flash', 'test-asr-key');
  const result = await resolveSpeechOutput(context, {
    url: 'https://cn-beijing.maas.qianwenaiapi.com/api/v1/services/audio/tts/SpeechSynthesizer',
    key: '', model: 'qwen-audio-3.1-tts-flash', voice: 'longanhuan_v3.1',
    request: { auth: 'bearer', keyHeader: '', template: '{"input":{"text":"{{text}}"}}',
      encoding: 'url', audioPath: 'output.audio.url' }
  });
  assert.equal(result.url, 'https://cn-beijing.maas.qianwenaiapi.com/api/v1/services/audio/tts/SpeechSynthesizer');
  assert.equal(result.voice, 'longanhuan_v3.1');
  assert.equal(result.key, 'test-asr-key');
});

test('direct recording defaults to system and remembers a saved mode independently of cloud settings', async t => {
  const { dir, store } = await harness(t);
  const context = { filesDir: dir };
  assert.equal(await readDefaultSpeechMode(context), 'system');
  await saveDefaultSpeechMode(context, 'cloud');
  assert.equal(await readDefaultSpeechMode({ filesDir: dir }), 'cloud');
  await store.clear();
  assert.equal(await readDefaultSpeechMode(context), 'cloud');
  await saveDefaultSpeechMode(context, 'system');
  assert.equal(await readDefaultSpeechMode(context), 'system');
});

test('default mode read failures remain explicit and allow a later retry', async t => {
  const { dir } = await harness(t);
  for (const stage of ['preferences-open', 'preferences-get']) {
    failure.at = stage;
    await assert.rejects(readDefaultSpeechMode({ filesDir: dir }), /默认语音模式读取失败/);
    failure.at = '';
    assert.equal(await readDefaultSpeechMode({ filesDir: dir }), 'system');
  }
});

test('default mode save reports native open, write and flush failures', async t => {
  const { dir } = await harness(t);
  for (const stage of ['preferences-open', 'preferences-put', 'credential-flush']) {
    failure.at = stage;
    await assert.rejects(saveDefaultSpeechMode({ filesDir: dir }, 'cloud'), /默认语音模式保存失败/);
    failure.at = '';
    await saveDefaultSpeechMode({ filesDir: dir }, 'system');
    assert.equal(await readDefaultSpeechMode({ filesDir: dir }), 'system');
  }
});

test('credential read reports a safe failure and keeps the stored credential available for retry', async t => {
  const { store } = await harness(t);
  await store.save('https://voice.invalid/v1', 'voice-model', 'anonymous-voice-key');
  failure.at = 'preferences-get';
  await assert.rejects(store.getKey(), /语音密钥读取失败/);
  failure.at = '';
  assert.equal(await store.getKey(), 'anonymous-voice-key');
});

test('a synchronous preference initialization failure can be retried on the same config store', async t => {
  const { dir } = await harness(t);
  const store = new SpeechConfigStore();
  failure.at = 'preferences-open';
  await assert.rejects(store.initialize({ filesDir: dir }), /语音配置读取失败/);
  failure.at = '';
  await store.initialize({ filesDir: dir });
  await store.save('https://voice.invalid/v1', 'voice-model', 'anonymous-voice-key');
  assert.equal(await store.getKey(), 'anonymous-voice-key');
});
test('stored custom hotwords take priority over built-in terms and selected current courses', async t => {
  const { dir } = await harness(t);
  const context = { filesDir: dir };
  const empty = await readSpeechHotwords(context);
  assert.deepEqual(empty, { words: [], courseWords: [] });
  const defaults = activeSpeechHotwords(empty, []);
  assert.ok(defaults.includes('高等数学') && defaults.includes('实验报告') && defaults.includes('Python'));
  await saveSpeechHotwords(context, {
    words: [' python ', 'Python', '实验报告', '<invalid>'],
    courseWords: ['近代史纲要', '大学物理', '已移除课程']
  });
  const stored = await readSpeechHotwords(context);
  assert.deepEqual(stored, { words: ['python', '实验报告'], courseWords: ['近代史纲要', '大学物理', '已移除课程'] });
  assert.deepEqual(activeSpeechHotwords(stored, ['近代史纲要', '未选择课程', '大学物理']),
    ['python', '实验报告', ...defaults.filter(word => word !== 'Python' && word !== '实验报告'), '近代史纲要']);
});
test('local replacement candidates retain more than 100 custom terms and complete course names', async t => {
  const { dir } = await harness(t), context = { filesDir: dir };
  const words = Array.from({ length: 150 }, (_, index) => '自定义学习术语' + index);
  const courseWords = ['概率论与数理统计', '大学生创新创业基础与实践'];
  await saveSpeechHotwords(context, { words, courseWords });
  const stored = await readSpeechHotwords(context);
  assert.deepEqual(stored, { words, courseWords });
  const active = activeSpeechHotwords(stored, courseWords);
  assert.deepEqual(active.slice(0, 150), words);
  assert.ok(active.includes(courseWords[0]) && active.includes(courseWords[1]));
  assert.ok(active.length > 150);
});

test('local candidate normalization keeps long mixed-language terms and removes duplicates', () => {
  const longWord = '计算机网络课程实验报告与实践问题分析';
  const mixedWord = '概率ABCDEF统计GHK';
  const result = normalizeSpeechHotwords([longWord, mixedWord, ' python ', 'Python', '<invalid>', '']);
  assert.deepEqual(result, [longWord, mixedWord, 'python']);
});

test('speech config persists metadata and credential separately; clear affects speech only', async t => {
  const { dir, store } = await harness(t);
  assert.equal(await store.getKey(), '');
  await store.save('https://voice.invalid/v1', 'model-a', 'anonymous-key');
  const metadata = await disk.readFile(join(dir, 'speech-settings.json'), 'utf8');
  assert.ok(!metadata.includes('anonymous-key'));
  const reopened = new SpeechConfigStore(); await reopened.initialize({ filesDir: dir });
  assert.equal(await reopened.getKey(), 'anonymous-key');
  assert.equal(reopened.getConfig().model, 'model-a');
  await reopened.clear();
  assert.equal(await reopened.getKey(), ''); assert.equal(reopened.getConfig().url, '');
});
for (const stage of ['fsync', 'rename', 'verify', 'credential-flush']) {
  test('failed ' + stage + ' preserves the old active configuration and credential', async t => {
    const { dir, store } = await harness(t);
    await store.save('https://old.invalid/v1', 'old', 'old-anonymous-key');
    failure.at = stage;
    await assert.rejects(store.save('https://new.invalid/v1', 'new', 'new-anonymous-key'));
    failure.at = '';
    assert.equal(store.getConfig().model, 'old'); assert.equal(await store.getKey(), 'old-anonymous-key');
    const reopened = new SpeechConfigStore(); await reopened.initialize({ filesDir: dir });
    assert.equal(reopened.getConfig().model, 'old'); assert.equal(await reopened.getKey(), 'old-anonymous-key');
  });
}
test('corrupt or unreadable settings are not silently treated as an empty configuration', async t => {
  const { dir } = await harness(t);
  await disk.writeFile(join(dir, 'speech-settings.json'), '{broken');
  await assert.rejects(new SpeechConfigStore().initialize({ filesDir: dir }));
  failure.at = 'access';
  await assert.rejects(new SpeechConfigStore().initialize({ filesDir: dir }));
});

test('speech can save without a separate key and sees changes to the matching chat key', async t => {
  const { dir, store } = await harness(t);
  activeProfile = { baseUrl: 'https://voice.invalid:443/v1', credentialId: 'chat' };
  chatKey = 'first-test-key';
  t.after(() => { activeProfile = undefined; chatKey = undefined; });
  await store.save('https://VOICE.invalid/v2', 'voice', '');
  assert.equal(store.getConfig().credentialId, '');
  assert.equal(vaults.get(dir).size, 0);
  assert.equal(store.getSharedKey(store.getConfig().url), 'first-test-key');
  chatKey = 'rotated-test-key';
  assert.equal(store.getSharedKey(store.getConfig().url), 'rotated-test-key');
  for (const other of ['http://voice.invalid', 'https://voice.invalid:444', 'https://voice.invalid.example', 'https://voice.invalid@other.invalid', 'https://voice.invalid\\@other.invalid']) {
    assert.equal(store.getSharedKey(other), '');
    await assert.rejects(store.save(other, 'voice', ''));
  }
  chatKey = undefined;
  assert.equal(await store.resolveKey(store.getConfig()), '');
  await store.save('https://voice.invalid/v2', 'voice', 'voice-backup-test-key');
  assert.equal(await store.resolveKey(store.getConfig()), 'voice-backup-test-key');
  chatKey = 'current-test-key';
  assert.equal(await store.resolveKey(store.getConfig()), 'voice-backup-test-key');
  activeProfile = { baseUrl: 'https://other.invalid/v1', credentialId: 'chat' };
  assert.equal(await store.resolveKey(store.getConfig()), 'voice-backup-test-key');
});

test('chat connection can supply a key but cannot supply the transcription URL', async t => {
  const { dir, store } = await harness(t);
  const baseUrl = 'https://relay.invalid/gateway/v1';
  activeProfile = { baseUrl, protocol: 'openai-chat-completions', credentialId: 'chat', model: 'text-chat' };
  chatKey = 'test-key';
  t.after(() => { activeProfile = undefined; chatKey = undefined; });
  assert.deepEqual(store.getEffectiveConfig(), { url: '', model: '', credentialId: '' });

  const endpoint = baseUrl + '/audio/transcriptions/';
  await store.save(endpoint, 'asr', '');
  assert.deepEqual(store.getEffectiveConfig(), { url: endpoint, model: 'asr', credentialId: '' });
  assert.equal(await store.resolveKey(store.getEffectiveConfig()), 'test-key');
  assert.equal(activeProfile.baseUrl, baseUrl);
  const reopened = new SpeechConfigStore();
  await reopened.initialize({ filesDir: dir });
  assert.equal(reopened.getEffectiveConfig().url, endpoint);
  await reopened.clear();
  assert.deepEqual(reopened.getEffectiveConfig(), { url: '', model: '', credentialId: '' });
});

test('legacy automatic speech settings do not derive an endpoint or reject stored metadata', async t => {
  const { dir } = await harness(t);
  activeProfile = { baseUrl: 'https://relay.invalid/v1', protocol: 'openai-chat-completions', credentialId: 'chat' };
  chatKey = 'test-key';
  t.after(() => { activeProfile = undefined; chatKey = undefined; });
  await disk.writeFile(join(dir, 'speech-settings.json'), JSON.stringify({
    url: '', model: '', credentialId: '', chatModels: {'connection|https://relay.invalid/v1/audio/transcriptions':'asr'}
  }));
  const store = new SpeechConfigStore();
  await store.initialize({ filesDir: dir });
  assert.deepEqual(store.getEffectiveConfig(), { url: '', model: '', credentialId: '' });
});

// Run the panel's actual mutation handlers against the preferences fixture.
async function hotwordPanel(context) {
  const source = await disk.readFile(new URL('../entry/src/main/ets/components/SpeechHotwordPanel.ets', import.meta.url), 'utf8');
  const methods = source.slice(source.indexOf('  private cleanDraft()'), source.indexOf('  @Builder'));
  const code = stripTypeScriptTypes('class Panel { ' + methods + ' }', { mode: 'transform' });
  const Panel = new Function('normalizeSpeechHotwords', 'saveSpeechHotwords', 'getAIStorageContext', code + '; return Panel;')(
    normalizeSpeechHotwords, saveSpeechHotwords, value => value);
  return Object.assign(new Panel(), {
    words: [], selected: ['近代史纲要'], busy: false, alive: true, draft: '',
    search: '', notice: '', getUIContext: () => ({ getHostContext: () => context })
  });
}

test('hotword list adds, searches and deletes with persisted course choices', async t => {
  const { dir } = await harness(t), context = { filesDir: dir };
  const panel = await hotwordPanel(context);
  panel.draft = ' 概率论与数理统计 ';
  await panel.submit();
  assert.deepEqual((await readSpeechHotwords(context)).words, ['概率论与数理统计']);
  panel.search = '数理';
  assert.deepEqual(panel.visibleWords(), ['概率论与数理统计']);
  await panel.remove('概率论与数理统计');
  assert.deepEqual(await readSpeechHotwords(context), { words: [], courseWords: ['近代史纲要'] });
});

test('hotword list accepts long terms beyond the old count limit and preserves drafts after save failures', async t => {
  const { dir } = await harness(t), context = { filesDir: dir };
  const panel = await hotwordPanel(context);
  panel.words = Array.from({ length: 100 }, (_, i) => '词条' + i);
  panel.draft = '计算机网络课程实验报告与实践问题分析';
  assert.equal(panel.draftError(), '');
  await panel.submit();
  assert.equal((await readSpeechHotwords(context)).words.length, 101);
  panel.draft = 'python'; await panel.submit();
  panel.draft = 'PYTHON';
  assert.match(panel.draftError(), /已存在/);
  const previous = panel.words.slice();
  panel.draft = '微积分';
  failure.at = 'preferences-put';
  await panel.submit();
  assert.equal(panel.draft, '微积分');
  assert.deepEqual(panel.words, previous);
  assert.equal(panel.busy, false);
  assert.match(panel.notice, /保存失败/);
});


test('custom narration settings keep the URL and template and never persist a shared or unused key', async t => {
  const { dir } = await harness(t);
  const context = { filesDir: dir };
  const request = { auth: 'none', keyHeader: 'x-unused', template:'{"say":"{{text}}"}',
    encoding:'base64', audioPath:'items[0].sound' };
  await saveSpeechOutputSettings(context, {
    url:'https://gateway.invalid/private/path/', model:'', voice:'', key:'unused-key', request
  });
  const stored = await readSpeechOutputSettings(context);
  assert.equal(stored.url, 'https://gateway.invalid/private/path/');
  assert.equal(stored.key, '');
  assert.deepEqual(stored.request, { ...request, keyHeader: '' });
  assert.equal((await resolveSpeechOutput(context, stored)).model, '');
});
