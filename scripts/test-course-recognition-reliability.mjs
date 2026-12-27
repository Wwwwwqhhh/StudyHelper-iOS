import assert from 'node:assert/strict';
import test from 'node:test';
import { api, testConfig, sampleSnapshot, sampleCandidate, call, toolResponse, scriptedModel } from './course-agent-test-api.mjs';

test('small frozen snapshot needs only inspect plus validate, preserving evidence and limits', async () => {
  const h = scriptedModel((_request, n) => toolResponse(n === 1 ? call('inspect_locked_page', {}, 'inspect') :
    call('validate_schedule_candidate', sampleCandidate(), 'candidate')));
  const config = testConfig(), original = structuredClone(config);
  const result = await new api.CourseAgentService(h.service).recognize(config, sampleSnapshot(), () => {});
  assert.equal(result.status, 'success', result.text);
  assert.equal(h.requests.length, 2);
  const read = JSON.parse(h.requests[1].messages.at(-1).content);
  assert.equal(read.completeRead, true);
  assert.deepEqual(read.reads[0].blocks.map(b => b.id), sampleSnapshot().regions[0].blocks.map(b => b.id));
  assert.ok(Buffer.byteLength(JSON.stringify(read)) <= 12288);
  assert.deepEqual(config, original, 'recognition must not overwrite ordinary chat configuration');
});

function largeSnapshot() {
  const snap = sampleSnapshot();
  const exemplar = snap.regions[0].blocks[0];
  snap.regions[0].blocks.unshift(...Array.from({ length: 40 }, (_, i) => ({ ...exemplar,
    id: 'extra-' + i, kind: 'header', text: '排课说明 ' + i, row: -1, column: -1 })));
  return snap;
}

test('large snapshots keep the 30-block cap, reject unread candidates and support bounded continuation', async () => {
  const steps = [call('inspect_locked_page', {}, 'i'), call('validate_schedule_candidate', sampleCandidate(), 'early'),
    call('read_schedule_regions', { reads: [{ regionId: 'r0', cursor: 30 }] }, 'batch'),
    call('validate_schedule_candidate', sampleCandidate(), 'valid')];
  const h = scriptedModel((_request, n) => toolResponse(steps[n - 1]));
  const result = await new api.CourseAgentService(h.service).recognize(testConfig(), largeSnapshot(), () => {});
  assert.equal(result.status, 'success', result.text);
  const initial = JSON.parse(h.requests[1].messages.at(-1).content);
  assert.equal(initial.completeRead, false);
  assert.equal(initial.reads.flatMap(r => r.blocks).length, 30);
  assert.equal(initial.regions[0].nextCursor, 30);
  assert.equal(JSON.parse(h.requests[2].messages.at(-1).content).ok, false);
  const tail = JSON.parse(h.requests[3].messages.at(-1).content);
  assert.equal(tail.completeRead, true);
  assert.equal(tail.reads[0].nextCursor, -1);
});

test('batch reads reject unknown regions, duplicate targets and more than four targets', async () => {
  for (const reads of [[{ regionId: 'not-authorized', cursor: 0 }],
    [{ regionId: 'r0', cursor: 0 }, { regionId: 'r0', cursor: 1 }],
    Array.from({ length: 5 }, (_, i) => ({ regionId: 'r' + i, cursor: 0 }))]) {
    const h = scriptedModel((_request, n) => toolResponse(n === 1 ? call('inspect_locked_page', {}, 'i') :
      n === 2 ? call('read_schedule_regions', { reads }, 'b') :
        call('request_import_clarification', { reason: '停止检查' }, 'stop')));
    assert.equal((await new api.CourseAgentService(h.service).recognize(testConfig(), largeSnapshot(), () => {})).status, 'error');
    assert.equal(JSON.parse(h.requests[2].messages.at(-1).content).ok, false);
  }
});

test('combined reads respect UTF-8 byte budget as well as node count', async () => {
  const snap = largeSnapshot();
  snap.regions[0].blocks.forEach((b, i) => { if (i < 40) b.text = '匿名排课资料'.repeat(400); });
  const h = scriptedModel((_request, n) => toolResponse(n === 1 ? call('inspect_locked_page', {}, 'i') :
    call('request_import_clarification', { reason: '结束有界读取测试' }, 's')));
  await new api.CourseAgentService(h.service).recognize(testConfig(), snap, () => {});
  const raw = h.requests[1].messages.at(-1).content;
  assert.ok(Buffer.byteLength(raw) <= 12288);
  assert.ok(JSON.parse(raw).reads.flatMap(r => r.blocks).length < 30);
});

test('recognition has a separate 120-second request budget, without changing chat settings', async () => {
  const sent = [];
  const config = testConfig();
  const service = new api.OpenAIChatService({ async send(request) {
    sent.push(request);
    return toolResponse(sent.length === 1 ? call('inspect_locked_page', {}, 'i') :
      call('validate_schedule_candidate', sampleCandidate(), 'v'));
  }, cancel() {} }, { getKey() { return 'anonymous'; } });
  await new api.CourseAgentService(service).recognize(config, sampleSnapshot(), () => {});
  assert.equal(sent[0].readTimeoutMs, 120000);
  assert.equal(config.readTimeoutMs, 30000);
});

test('one batch can finish two regions without losing region-specific cursors or evidence', async () => {
  const snap = sampleSnapshot(), header = snap.regions[0].blocks[0];
  for (const [id, count] of [['notes', 40], ['legend', 5]]) {
    snap.regions.push({ id, kind: 'context', label: '全学期说明', blocks: Array.from({ length: count }, (_, i) =>
      ({ ...header, id: id + '-' + i, kind: 'context', text: '学期说明 ' + i, row: -1, column: -1 })) });
  }
  const steps = [call('inspect_locked_page', {}, 'i'),
    call('read_schedule_regions', { reads: [{ regionId: 'notes', cursor: 27 }, { regionId: 'legend', cursor: 0 }] }, 'b'),
    call('validate_schedule_candidate', sampleCandidate(), 'v')];
  const h = scriptedModel((_request, n) => toolResponse(steps[n - 1]));
  assert.equal((await new api.CourseAgentService(h.service).recognize(testConfig(), snap, () => {})).status, 'success');
  const bundle = JSON.parse(h.requests[2].messages.at(-1).content);
  assert.equal(bundle.completeRead, true);
  assert.deepEqual(bundle.reads.map(r => [r.regionId, r.blocks.length, r.nextCursor]), [['notes', 13, -1], ['legend', 5, -1]]);
});

test('a transport timeout ends this task without a second paid request', async () => {
  let requests = 0;
  const service = new api.OpenAIChatService({ async send() { requests++; throw new api.AIHttpTransportError(2300028); },
    cancel() {} }, { getKey() { return 'anonymous'; } });
  const result = await new api.CourseAgentService(service).recognize(testConfig(), sampleSnapshot(), () => {});
  assert.equal(result.errorCode, 'timeout');
  assert.equal(result.retryable, true);
  assert.equal(requests, 1);
});

test('invalid recognition budgets fail locally before model access', async () => {
  const h = scriptedModel(() => { throw Error('must not call'); });
  const result = await new api.CourseAgentService(h.service).recognize(testConfig(), sampleSnapshot(), () => {},
    { readTimeoutMs: 0, totalTimeoutMs: 300000 });
  assert.equal(result.errorCode, 'configuration');
  assert.equal(h.requests.length, 0);
});

test('total deadline cancels a stalled request, returns a retryable failure and never auto-retries', async () => {
  let sent = 0, cancelled = 0;
  const service = new api.OpenAIChatService({ send() { sent++; return new Promise(() => {}); },
    cancel() { cancelled++; } }, { getKey() { return 'anonymous'; } });
  const result = await new api.CourseAgentService(service).recognize(testConfig(), sampleSnapshot(), () => {},
    { readTimeoutMs: 1000, totalTimeoutMs: 1100 });
  assert.equal(result.errorCode, 'task_timeout');
  assert.equal(result.retryable, true);
  assert.equal(sent, 1);
  assert.equal(cancelled, 1);
});

for (const [native, expected, retryable] of [[2300028, 'timeout', true], [2300006, 'dns', true],
  [2300007, 'connection', true], [2300060, 'tls', false]]) {
  test('native transport error is classified without revealing credentials: ' + expected, async () => {
    let requests = 0;
    const service = new api.OpenAIChatService({ async send() { requests++; throw new api.AIHttpTransportError(native); },
      cancel() {} }, { getKey() { return 'secret-not-for-logs'; } });
    const result = await service.complete(testConfig(), [], api.courseExtractionTools());
    assert.equal(result.errorCode, expected);
    assert.equal(result.retryable, retryable);
    assert.ok(!JSON.stringify(result).includes('secret-not-for-logs'));
    assert.equal(requests, 1);
  });
}
