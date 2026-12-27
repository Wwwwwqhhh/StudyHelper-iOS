// Execute the same pure ArkTS parser/service after erasing types.
// Native resource APIs are checked by the HarmonyOS/Android builds.
import assert from 'node:assert/strict';
import test from 'node:test';
import { readFile } from 'node:fs/promises';
import { stripTypeScriptTypes } from 'node:module';

const paths = [
  '../entry/src/main/ets/models/AIConfigModels.ets',
  '../entry/src/main/ets/services/AIConfigParser.ets',
  '../entry/src/main/ets/services/AIConfigService.ets'
];
const chunks = [];
for (const relative of paths) {
  try {
    const source = await readFile(new URL(relative, import.meta.url), 'utf8');
    chunks.push(source.replace(/^import\s+.*from\s+['"].*['"];?\r?\n/gm, ''));
  } catch (error) {
    if (relative.endsWith('/AIConfigService.ets') && error.code === 'ENOENT') continue;
    throw error;
  }
}
const moduleText = stripTypeScriptTypes(chunks.join('\n'), { mode: 'transform' });
const { parseAIConfig, AIConfigService } = await import('data:text/javascript;base64,' +
  Buffer.from(moduleText).toString('base64'));
const template = JSON.parse(await readFile(new URL(
  '../entry/src/main/resources/rawfile/ai-config.json', import.meta.url), 'utf8'));

function configured() {
  const value = structuredClone(template);
  const first = value.profiles[0];
  first.provider = 'example';
  first.protocol = 'openai-chat-completions';
  first.baseUrl = 'https://example.com/v1/';
  first.model = 'test-model-a';
  first.credentialId = 'test-key-a';
  first.supportsAudioInput = true;
  value.profiles.push({ ...first, id: 'second', model: 'test-model-b',
    supportsAudioInput: false });
  return value;
}

test('blank template remains unconfigured', () => {
  assert.equal(parseAIConfig(JSON.stringify(template)).status, 'unconfigured');
});
test('selects the requested profile and normalizes a trailing slash', () => {
  const value = configured();
  const first = parseAIConfig(JSON.stringify(value));
  assert.equal(first.status, 'configured');
  assert.equal(first.config.profiles[0].baseUrl, 'https://example.com/v1');
  value.activeProfile = 'second';
  const second = parseAIConfig(JSON.stringify(value));
  assert.equal(second.status, 'configured');
  assert.equal(second.config.activeProfile, 'second');
  const active = second.config.profiles.find(profile => profile.id === 'second');
  assert.equal(active.model, 'test-model-b');
  assert.equal(active.supportsAudioInput, false);
});
for (const root of [null, [], 42, true, 'text']) {
  test(`rejects root ${JSON.stringify(root)}`, () => {
    assert.equal(parseAIConfig(JSON.stringify(root)).status, 'invalid');
  });
}
test('rejects broken JSON', () => assert.equal(parseAIConfig('{').status, 'invalid'));

const invalidMutations = [
  ['unsupported schema', v => { v.schemaVersion = 2; }],
  ['null profiles', v => { v.profiles = null; }],
  ['no profiles', v => { v.profiles = []; }],
  ['null profile', v => { v.profiles[0] = null; }],
  ['array profile', v => { v.profiles[0] = []; }],
  ['duplicate ids', v => { v.profiles[1].id = v.profiles[0].id; }],
  ['missing active profile', v => { v.activeProfile = 'missing'; }],
  ['numeric model', v => { v.profiles[0].model = 12; }],
  ['text audio flag', v => { v.profiles[0].supportsAudioInput = 'true'; }],
  ['null tool flag', v => { v.profiles[0].supportsToolCalling = null; }],
  ['short connection timeout', v => { v.connectTimeoutMs = 999; }],
  ['long read timeout', v => { v.readTimeoutMs = 300001; }],
  ['fractional timeout', v => { v.readTimeoutMs = 1500.5; }],
  ['HTTP address', v => { v.profiles[0].baseUrl = 'http://example.com/v1'; }],
  ['credentials in address', v => { v.profiles[0].baseUrl = 'https://key@example.com/v1'; }],
  ['query in address', v => { v.profiles[0].baseUrl = 'https://example.com/v1?key=secret'; }],
  ['fragment in address', v => { v.profiles[0].baseUrl = 'https://example.com/v1#fragment'; }],
  ['full chat endpoint', v => { v.profiles[0].baseUrl = 'https://example.com/v1/chat/completions'; }],
  ['slash-only address', v => { v.profiles[0].baseUrl = '////'; }],
  ['out-of-range IPv4 address', v => { v.profiles[0].baseUrl = 'https://999.999.999.999/v1'; }],
  ['dot-segment chat endpoint', v => { v.profiles[0].baseUrl = 'https://example.com/v1/chat/completions/.'; }]
];
for (const [name, mutate] of invalidMutations) {
  test(`rejects ${name}`, () => {
    const value = configured();
    mutate(value);
    assert.equal(parseAIConfig(JSON.stringify(value)).status, 'invalid');
  });
}
for (const name of ['provider', 'protocol', 'baseUrl', 'model', 'credentialId']) {
  test(`blank active ${name} means unconfigured`, () => {
    const value = configured();
    value.profiles[0][name] = '  ';
    assert.equal(parseAIConfig(JSON.stringify(value)).status, 'unconfigured');
  });
}
test('preserves custom protocol metadata without converting it', () => {
  const value = configured();
  value.profiles[0].protocol = 'custom-protocol';
  assert.equal(parseAIConfig(JSON.stringify(value)).config.profiles[0].protocol,
    'custom-protocol');
});

test('initialization reads once and exposes loading until the resource arrives', async () => {
  const service = new AIConfigService();
  let reads = 0;
  let finish;
  const reader = { readConfigText() {
    reads++;
    return new Promise(resolve => { finish = resolve; });
  } };
  assert.equal(service.getResult().status, 'loading');
  assert.equal(service.getActiveProfile(), undefined);
  const first = service.initialize(reader);
  const second = service.initialize(reader);
  assert.equal(first, second);
  assert.equal(service.getResult().status, 'loading');
  finish(JSON.stringify(configured()));
  await first;
  await service.initialize(reader);
  assert.equal(reads, 1);
  assert.equal(service.getResult().status, 'configured');
  assert.equal(service.getActiveProfile().model, 'test-model-a');
});
test('returned configuration and active profile cannot mutate stored state', async () => {
  const service = new AIConfigService();
  const value = configured();
  value.activeProfile = 'second';
  await service.initialize({ async readConfigText() { return JSON.stringify(value); } });
  const result = service.getResult();
  result.status = 'invalid';
  result.config.profiles[1].model = 'changed';
  result.config.profiles.push({ ...result.config.profiles[0], id: 'third' });
  service.getActiveProfile().model = 'also changed';
  assert.equal(service.getResult().status, 'configured');
  assert.equal(service.getResult().config.profiles.length, 2);
  assert.equal(service.getActiveProfile().model, 'test-model-b');
});
test('read failure resolves safely without leaking the underlying error', async () => {
  const service = new AIConfigService();
  await service.initialize({ async readConfigText() { throw new Error('secret-key'); } });
  assert.equal(service.getResult().status, 'read-error');
  assert.equal(service.getResult().message.includes('secret-key'), false);
  assert.equal(service.getActiveProfile(), undefined);
});
test('configuration version changes only after successful persistence, including equal-value saves',async()=>{
  const service=new AIConfigService();let fail=false;
  await service.initialize({async readConfigText(){return JSON.stringify(configured());}},
    {async readConfigText(){return undefined;},async saveConfigText(){if(fail)throw Error('disk');}});
  const initial=service.getVersion();
  assert.equal(await service.saveConfiguration(configured()),true);assert.equal(service.getVersion(),initial+1);
  fail=true;assert.equal(await service.saveConfiguration(configured()),false);assert.equal(service.getVersion(),initial+1);
});
for (const [name, text, status] of [
  ['blank template', JSON.stringify(template), 'unconfigured'],
  ['broken JSON', '{', 'invalid']
]) {
  test(`initialization of ${name} keeps an unavailable profile disabled`, async () => {
    const service = new AIConfigService();
    await service.initialize({ async readConfigText() { return text; } });
    assert.equal(service.getResult().status, status);
    assert.equal(service.getActiveProfile(), undefined);
  });
}
