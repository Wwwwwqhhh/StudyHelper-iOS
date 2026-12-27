// Run the production ArkTS logic with native network/storage boundaries injected.
import assert from 'node:assert/strict';
import test from 'node:test';
import { readFile } from 'node:fs/promises';
import { stripTypeScriptTypes } from 'node:module';

const parts = [];
for (const path of ['models/AIConfigModels.ets', 'models/AIChatModels.ets',
  'services/AIConfigParser.ets', 'services/AIConfigService.ets', 'services/AIConnectionService.ets']) {
  try {
    parts.push((await readFile(new URL('../entry/src/main/ets/' + path, import.meta.url), 'utf8'))
      .replace(/^import\s+.*from\s+['"].*['"];?\r?\n/gm, ''));
  } catch (error) {
    if (path.endsWith('AIConnectionService.ets') && error.code === 'ENOENT') continue;
    throw error;
  }
}
const logic = await import('data:text/javascript;base64,' + Buffer.from(
  stripTypeScriptTypes(parts.join('\n'), { mode: 'transform' })).toString('base64'));
const template = await readFile(new URL('../entry/src/main/resources/rawfile/ai-config.json', import.meta.url), 'utf8');
const address = 'https://example.com/compatible-mode/v1';
const key = 'test-only-key';

async function fixture(response = { statusCode: 200, body: JSON.stringify({ data: [{ id: 'chat-a' }, { id: 'chat-b' }] }) }) {
  let disk;
  const keys = new Map();
  const store = {
    async readConfigText() { return disk; },
    async saveConfigText(text) { disk = text; }
  };
  const config = new logic.AIConfigService();
  await config.initialize({ async readConfigText() { return template; } }, store);
  const requests = [];
  const transport = {
    async send(request) { requests.push(request); return response; }, cancel() {}
  };
  const credentials = {
    async save(id, value) { keys.set(id, value); return true; },
    async remove(id) { keys.delete(id); },
    async clear() { keys.clear(); return true; }
  };
  assert.equal(typeof logic.AIConnectionService, 'function', 'Model discovery and selection service is missing');
  return { connection: new logic.AIConnectionService(transport, config, credentials),
    config, store, credentials, transport, requests, keys, disk: () => disk };
}

test('discovers using authenticated GET and normalizes full completion URLs', async () => {
  const f = await fixture();
  const result = await f.connection.discover(address + '/chat/completions/', key);
  assert.equal(result.status, 'success');
  assert.deepEqual(result.models, ['chat-a', 'chat-b']);
  assert.equal(f.requests[0].url, address + '/models');
  assert.equal(f.requests[0].method, 'GET');
  assert.equal(f.requests[0].apiKey, key);
  assert.equal(f.config.getResult().status, 'unconfigured');
});

test('explicit image capability from the model catalogue survives saving and reload', async () => {
  const f = await fixture({ statusCode: 200, body: JSON.stringify({ data: [
    { id: 'vision', architecture: { input_modalities: ['text', 'image'] } },
    { id: 'text', input_modalities: ['text'] }
  ] }) });
  for (const [model, supportsImageInput] of [['vision', true], ['text', false]]) {
    await f.connection.discover(address, key);
    assert.equal((await f.connection.select(address, key, model)).status, 'success');
    assert.equal(logic.parseAIConfig(f.disk()).config.profiles[0].supportsImageInput, supportsImageInput);
  }
});

test('clear removes all credentials and persists blank settings across restart, overriding packaged defaults', async () => {
  const f = await fixture();
  await f.connection.discover(address, key);
  await f.connection.select(address, key, 'chat-a');
  const packaged = f.disk();
  f.keys.set('obsolete-key', 'obsolete-test-secret');
  assert.equal((await f.connection.clear()).status, 'success');
  assert.equal(f.keys.size, 0);
  assert.equal(f.config.getActiveProfile(), undefined);
  assert.equal(f.config.getResult().status, 'unconfigured');
  assert.ok(!f.disk().includes(address));
  assert.ok(!f.disk().includes('chat-a'));
  const restarted = new logic.AIConfigService();
  await restarted.initialize({ async readConfigText() { return packaged; } }, f.store);
  assert.equal(restarted.getResult().status, 'unconfigured');
  assert.equal(restarted.getActiveProfile(), undefined);
  assert.equal((await f.connection.select(address, key, 'chat-a')).status, 'error');
});

test('clear cancels pending discovery so late responses cannot restore selectable models', async () => {
  const f = await fixture();
  let finish;
  f.transport.send = () => new Promise(resolve => { finish = resolve; });
  const pending = f.connection.discover(address, key);
  assert.equal((await f.connection.clear()).status, 'success');
  finish({ statusCode: 200, body: '{"data":[{"id":"chat-a"}]}' });
  assert.equal((await pending).status, 'cancelled');
  assert.equal((await f.connection.select(address, key, 'chat-a')).status, 'error');
});

test('failed blank-config write reports failure without claiming old disk data is cleared', async () => {
  const f = await fixture();
  await f.connection.discover(address, key);
  await f.connection.select(address, key, 'chat-a');
  const previous = f.disk();
  f.store.saveConfigText = async () => { throw new Error(key); };
  const result = await f.connection.clear();
  assert.equal(result.status, 'error');
  assert.ok(!result.message.includes(key));
  assert.equal(f.disk(), previous);
});

test('credential cleanup failure leaves cloud disabled and can be retried', async () => {
  const f = await fixture();
  await f.connection.discover(address, key);
  await f.connection.select(address, key, 'chat-a');
  f.credentials.clear = async () => false;
  assert.equal((await f.connection.clear()).status, 'error');
  assert.equal(f.config.getActiveProfile(), undefined);
  f.credentials.clear = async () => { f.keys.clear(); return true; };
  assert.equal((await f.connection.clear()).status, 'success');
  assert.equal(f.keys.size, 0);
});

test('accepts a models URL and deduplicates valid IDs', async () => {
  const f = await fixture({ statusCode: 200, body: JSON.stringify({ data: [
    { id: 'chat-b' }, null, { id: '' }, { id: 5 }, { id: 'chat-a' }, { id: 'chat-b' }
  ] }) });
  const result = await f.connection.discover(address + '/models', key);
  assert.deepEqual(result.models, ['chat-a', 'chat-b']);
  assert.equal(f.requests[0].url, address + '/models');
});

test('gateway root falls back to v1 and selection persists the resolved base URL', async () => {
  const f = await fixture();
  f.transport.send = async request => {
    f.requests.push(request);
    return request.url.endsWith('/v1/models') ?
      { statusCode: 200, body: '{"data":[{"id":"chat-a"}]}' } : { statusCode: 404, body: 'Not Found' };
  };
  const gateway = 'https://example.com/gateway';
  assert.equal((await f.connection.discover(gateway, key)).status, 'success');
  assert.deepEqual(f.requests.map(request => request.url), [gateway + '/models', gateway + '/v1/models']);
  assert.equal((await f.connection.select(gateway, key, 'chat-a')).status, 'success');
  assert.equal(f.config.getActiveProfile().baseUrl, gateway + '/v1');
});

test('explicit API version never appends another v1 after 404', async () => {
  const f = await fixture({ statusCode: 404, body: 'Not Found' });
  await f.connection.discover(address, key);
  assert.equal(f.requests.length, 1);
});

test('authentication failures never trigger route fallback', async () => {
  const f = await fixture({ statusCode: 401, body: 'Unauthorized' });
  await f.connection.discover('https://example.com/gateway', key);
  assert.equal(f.requests.length, 1);
});

for (const [statusCode, error, expected] of [
  [401, { message: "You didn't provide an API key.", code: null }, '未收到'],
  [401, { message: 'Incorrect API key provided: '+key, code: 'invalid_api_key' }, '不接受'],
  [403, { message: 'Access denied '+key, code: 'AccessDenied' }, '拒绝访问'],
  [401, { message: key, code: key }, '尚不能确定'],
  [401, { message: 'API key does not have permission to list models', code: null }, '权限'],
]) {
  test(`authentication diagnostic classifies ${expected} without disclosing server text`, async () => {
    const f = await fixture({ statusCode, body: JSON.stringify({error}) });
    const result = await f.connection.discover(address, key);
    assert.ok(result.message.includes(expected), result.message);
    assert.ok(result.message.includes(String(statusCode)));
    assert.ok(!result.message.includes(key));
    assert.equal(f.requests.length, 1);
  });
}

test('cancellation between initial route and fallback prevents the second request', async () => {
  const f = await fixture();
  f.transport.send = async request => {
    f.requests.push(request);
    f.connection.cancel();
    return { statusCode: 404, body: 'Not Found' };
  };
  assert.equal((await f.connection.discover('https://example.com/gateway', key)).status, 'cancelled');
  assert.equal(f.requests.length, 1);
});

for (const invalid of ['http://example.com/v1', 'https://key@example.com/v1',
  'https://example.com/v1?apiKey=secret', 'https://example.com:99999/v1', '']) {
  test(`rejects invalid URL before network request: ${invalid}`, async () => {
    const f = await fixture();
    assert.equal((await f.connection.discover(invalid, key)).status, 'error');
    assert.equal(f.requests.length, 0);
  });
}

test('rejects empty or whitespace-containing API keys before request', async () => {
  const f = await fixture();
  for (const value of ['', 'bad key', 'bad\nkey']) {
    assert.equal((await f.connection.discover(address, value)).status, 'error');
  }
  assert.equal(f.requests.length, 0);
});

for (const code of [401, 403, 404, 429, 500]) {
  test(`handles HTTP ${code} without reflecting credentials or server body`, async () => {
    const f = await fixture({ statusCode: code, body: key });
    const result = await f.connection.discover(address, key);
    assert.equal(result.status, 'error');
    assert.ok(!result.message.includes(key));
    assert.deepEqual(result.models, []);
  });
}

for (const body of ['{', 'null', '[]', '{}', '{"data":[]}', '{"data":[{"id":false}]}']) {
  test(`handles invalid or empty model list: ${body}`, async () => {
    const f = await fixture({ statusCode: 200, body });
    assert.equal((await f.connection.discover(address, key)).status, 'error');
  });
}

test('network failure preserves current configuration and hides raw error', async () => {
  const f = await fixture();
  f.transport.send = async () => { throw new Error(key); };
  const result = await f.connection.discover(address, key);
  assert.equal(result.status, 'error');
  assert.ok(!result.message.includes(key));
  assert.equal(f.config.getResult().status, 'unconfigured');
});

for (const [code,expected] of [[2300028,'超时'],[2300006,'域名'],[2300007,'连接'],[2300060,'证书']]) {
  test(`model discovery reports native network cause ${code} without implying a bad key`, async () => {
    const f=await fixture();
    f.transport.send=async()=>{throw new logic.AIHttpTransportError(code);};
    const result=await f.connection.discover(address,key);
    assert.equal(result.status,'error');assert.ok(result.message.includes(expected));assert.ok(result.message.includes(String(code)));assert.ok(!result.message.includes(key));assert.ok(!result.message.includes('认证失败'));
  });
}
test('invalid JSON is distinguished from a transport timeout',async()=>{
  const f=await fixture({statusCode:200,body:'<html>gateway</html>'});
  const result=await f.connection.discover(address,key);
  assert.ok(result.message.includes('JSON'));assert.ok(!result.message.includes('超时'));assert.ok(!result.message.includes('<html>'));
});

test('selection writes reloadable config without key and makes it active immediately', async () => {
  const f = await fixture();
  await f.connection.discover(address, key);
  assert.equal((await f.connection.select(address, key, 'chat-b')).status, 'success');
  const profile = f.config.getActiveProfile();
  assert.equal(profile.baseUrl, address);
  assert.equal(profile.model, 'chat-b');
  assert.equal(f.keys.get(profile.credentialId), key);
  assert.ok(!f.disk().includes(key));
  assert.equal(profile.supportsAudioInput, false);
  assert.equal(profile.supportsToolCalling, false);
  const restarted = new logic.AIConfigService();
  await restarted.initialize({ async readConfigText() { throw new Error('Packaged fallback must not win'); } }, f.store);
  assert.equal(restarted.getActiveProfile().model, 'chat-b');
});

test('cannot select a model after URL or key changes or before discovery', async () => {
  const f = await fixture();
  assert.equal((await f.connection.select(address, key, 'chat-a')).status, 'error');
  await f.connection.discover(address, key);
  for (const args of [[address + '/other', key, 'chat-a'], [address, 'other-key', 'chat-a'], [address, key, 'unknown']]) {
    assert.equal((await f.connection.select(...args)).status, 'error');
  }
  assert.equal(f.disk(), undefined);
});

test('failed credential save leaves previous model active', async () => {
  const f = await fixture();
  await f.connection.discover(address, key);
  await f.connection.select(address, key, 'chat-a');
  const oldDisk = f.disk();
  f.credentials.save = async () => false;
  assert.equal((await f.connection.select(address, key, 'chat-b')).status, 'error');
  assert.equal(f.config.getActiveProfile().model, 'chat-a');
  assert.equal(f.disk(), oldDisk);
});

test('failed config write leaves previous config and key intact', async () => {
  const f = await fixture();
  await f.connection.discover(address, key);
  await f.connection.select(address, key, 'chat-a');
  const oldDisk = f.disk();
  const oldProfile = f.config.getActiveProfile();
  f.store.saveConfigText = async () => { throw new Error('Disk full'); };
  assert.equal((await f.connection.select(address, key, 'chat-b')).status, 'error');
  assert.equal(f.config.getActiveProfile().model, 'chat-a');
  assert.equal(f.disk(), oldDisk);
  assert.equal(f.keys.get(oldProfile.credentialId), key);
  assert.equal(f.keys.size, 1);
});

test('successful replacement removes the previous runtime key after commit', async () => {
  const f = await fixture();
  await f.connection.discover(address, key);
  await f.connection.select(address, key, 'chat-a');
  const oldId = f.config.getActiveProfile().credentialId;
  await f.connection.select(address, key, 'chat-b');
  assert.equal(f.keys.has(oldId), false);
  assert.equal(f.keys.size, 1);
  assert.equal(f.keys.get(f.config.getActiveProfile().credentialId), key);
});

test('obsolete key cleanup failure does not report a committed selection as failed', async () => {
  const f = await fixture();
  await f.connection.discover(address, key);
  await f.connection.select(address, key, 'chat-a');
  f.credentials.remove = async () => { throw new Error('Cleanup failed'); };
  assert.equal((await f.connection.select(address, key, 'chat-b')).status, 'success');
  assert.equal(f.config.getActiveProfile().model, 'chat-b');
});

test('cancelling discovery invalidates stale async response and selection', async () => {
  const f = await fixture();
  let finish;
  f.transport.send = () => new Promise(resolve => { finish = resolve; });
  const pending = f.connection.discover(address, key);
  f.connection.cancel();
  finish({ statusCode: 200, body: '{"data":[{"id":"chat-a"}]}' });
  assert.equal((await pending).status, 'cancelled');
  assert.equal((await f.connection.select(address, key, 'chat-a')).status, 'error');
});

test('new discovery replaces old result, even when old request completes last', async () => {
  const f = await fixture();
  let firstFinish;
  f.transport.send = () => new Promise(resolve => { firstFinish = resolve; });
  const first = f.connection.discover(address, key);
  f.transport.send = async () => ({ statusCode: 200, body: '{"data":[{"id":"fresh-model"}]}' });
  const second = await f.connection.discover(address, 'new-key');
  firstFinish({ statusCode: 200, body: '{"data":[{"id":"stale-model"}]}' });
  assert.equal((await first).status, 'cancelled');
  assert.equal(second.status, 'success');
  assert.equal((await f.connection.select(address, 'new-key', 'fresh-model')).status, 'success');
});

test('tool switch saves immediately without discovery or credential replacement and survives restart', async () => {
  const f = await fixture();
  await f.connection.discover(address, key);
  await f.connection.select(address, key, 'chat-a', false);
  f.connection.cancel();
  const before = f.config.getResult().config;
  const requests = f.requests.length;
  const keys = [...f.keys.entries()];
  assert.equal((await f.connection.setCourseTools(true)).status, 'success');
  const expected = structuredClone(before);
  expected.profiles[0].supportsToolCalling = true;
  assert.deepEqual(f.config.getResult().config, expected);
  assert.deepEqual(JSON.parse(f.disk()), expected);
  assert.equal(f.requests.length, requests);
  assert.deepEqual([...f.keys.entries()], keys);
  const restart = new logic.AIConfigService();
  await restart.initialize({ async readConfigText() { return template; } }, f.store);
  assert.equal(restart.getActiveProfile().supportsToolCalling, true);
  assert.equal((await f.connection.setCourseTools(false)).status, 'success');
  assert.equal(f.config.getActiveProfile().supportsToolCalling, false);
  assert.equal(JSON.parse(f.disk()).profiles[0].supportsToolCalling, false);
});

test('individual tool permission survives restart and model changes; failed saves keep the previous choices', async () => {
  const f = await fixture();
  await f.connection.discover(address, key);
  await f.connection.select(address, key, 'chat-a', true);
  assert.equal((await f.connection.setToolPermission('query_homework', false)).status, 'success');
  const saved = f.config.getResult();
  const copied = f.config.getActiveProfile(); copied.toolPermissions.query_homework = true;
  assert.equal(f.config.getActiveProfile().toolPermissions.query_homework, false);
  const restart = new logic.AIConfigService();
  await restart.initialize({ async readConfigText() { return template; } }, f.store);
  assert.equal(restart.getActiveProfile().toolPermissions.query_homework, false);
  const save = f.store.saveConfigText;
  f.store.saveConfigText = async () => { throw Error('disk failure'); };
  assert.equal((await f.connection.setToolPermission('query_homework', true)).status, 'error');
  assert.deepEqual(f.config.getResult(), saved);
  f.store.saveConfigText = save;
  await f.connection.discover(address, key);
  await f.connection.select(address, key, 'chat-b', true);
  assert.equal(f.config.getActiveProfile().toolPermissions.query_homework, false);
  assert.equal((await f.connection.setToolPermission('unknown', true)).status, 'error');
});

test('failed tool switch retains saved state and permits retry', async () => {
  const f = await fixture();
  await f.connection.discover(address, key);
  await f.connection.select(address, key, 'chat-a', false);
  const before = f.config.getResult();
  const disk = f.disk();
  const save = f.store.saveConfigText;
  f.store.saveConfigText = async () => { throw Error('disk failure'); };
  assert.equal((await f.connection.setCourseTools(true)).status, 'error');
  assert.deepEqual(f.config.getResult(), before);
  assert.equal(f.disk(), disk);
  f.store.saveConfigText = save;
  assert.equal((await f.connection.setCourseTools(true)).status, 'success');
});

test('unconfigured tool switch cannot report success', async () => {
  const f = await fixture();
  assert.equal((await f.connection.setCourseTools(true)).status, 'error');
  assert.equal(f.config.getResult().status, 'unconfigured');
  assert.equal(f.requests.length, 0);
  assert.equal(f.keys.size, 0);
});

test('pending tool switch keeps old active state and blocks competing mutations', async () => {
  const f = await fixture();
  await f.connection.discover(address, key);
  await f.connection.select(address, key, 'chat-a', false);
  const save = f.store.saveConfigText;
  let release;
  f.store.saveConfigText = async text => { await new Promise(resolve => { release = resolve; }); await save(text); };
  const pending = f.connection.setCourseTools(true);
  assert.equal(f.config.getActiveProfile().supportsToolCalling, false);
  assert.equal((await f.connection.setCourseTools(false)).status, 'error');
  assert.equal((await f.connection.clear()).status, 'error');
  assert.equal((await f.connection.select(address, key, 'chat-b')).status, 'error');
  release();
  assert.equal((await pending).status, 'success');
  assert.equal(f.config.getActiveProfile().supportsToolCalling, true);
});

test('connection test uses draft credentials and a real chat request without saving or clearing model choices', async () => {
  const f = await fixture();
  await f.connection.discover(address, key);
  await f.connection.select(address, key, 'chat-a');
  const previousConfig = f.disk();
  const previousKeys = [...f.keys];
  f.transport.send = async request => {
    f.requests.push(request);
    return { statusCode: 200, body: '{"choices":[{"message":{"role":"assistant","content":"OK"}}]}' };
  };
  const gateway = 'https://tokendance.space/gateway/v1';
  const result = await f.connection.testConnection(gateway + '/chat/completions/', 'draft-credential', 'chat-a');
  assert.equal(result.status, 'success');
  const request = f.requests.at(-1);
  assert.equal(request.url, gateway + '/chat/completions');
  assert.equal(request.apiKey, 'draft-credential');
  assert.deepEqual(JSON.parse(request.body), {
    model: 'chat-a', messages: [{ role: 'user', content: 'Reply with only OK.' }], stream: false
  });
  assert.equal(f.disk(), previousConfig);
  assert.deepEqual([...f.keys], previousKeys);
  assert.equal((await f.connection.select(address, key, 'chat-b')).status, 'success');
});

test('connection test handles rejected credentials and invalid replies without exposing gateway content', async () => {
  const f = await fixture();
  for (const [statusCode, body] of [
    [401, 'private'], [403, 'private'], [404, 'private'], [429, 'private'],
    [200, '{"error":{"message":"private"}}'], [200, '{"data":[]}'], [200, 'private']
  ]) {
    f.transport.send = async () => ({ statusCode, body });
    const result = await f.connection.testConnection(address, key, 'chat-a');
    assert.equal(result.status, 'error');
    if (statusCode !== 200) assert.match(result.message, new RegExp('HTTP ' + statusCode));
    assert.doesNotMatch(result.message, /private/);
  }
  f.transport.send = async () => { throw new logic.AIHttpTransportError(2300028); };
  assert.match((await f.connection.testConnection(address, key, 'chat-a')).message, /超时/);
});

test('connection test validates the draft and ignores a response after cancellation', async () => {
  const f = await fixture();
  for (const args of [['bad url', key, 'chat-a'], [address, 'bad key', 'chat-a'], [address, key, '']]) {
    assert.equal((await f.connection.testConnection(...args)).status, 'error');
  }
  assert.equal(f.requests.length, 0);
  let finish;
  f.transport.send = () => new Promise(resolve => { finish = resolve; });
  const pending = f.connection.testConnection(address, key, 'chat-a');
  f.connection.cancel();
  finish({ statusCode: 401, body: 'private' });
  assert.equal((await pending).status, 'cancelled');
});
