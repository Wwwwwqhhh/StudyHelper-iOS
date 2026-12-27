import assert from 'node:assert/strict';
import test from 'node:test';
import { api, testConfig, call, toolResponse } from './course-agent-test-api.mjs';
import { runGraph } from '../tools/agent-runtime/src/graph.mjs';

const searchConfig = model => { const c = testConfig(); c.profiles[0].model = model; return c; };
const qwenAnswer = (usage = { x_tools: { search: { count: 1 } } }) => ({ choices: [{ finish_reason: 'stop', message: { content: '检索摘要' } }], usage });
const sources = [{ title: '匿名权威资料', url: 'https://example.org/lesson' }];

test('Qwen search reuses exact active gateway, model and key and sends query only', async () => {
  const config = searchConfig('qwen-plus');
  let requests = 0;
  const client = new api.ExistingConnectionWebSearch({ send: async r => {
    requests++; assert.equal(r.url, 'https://fixture.invalid/v1/chat/completions');
    assert.equal(r.apiKey, 'anonymous-existing-key');
    const body = JSON.parse(r.body);
    assert.equal(body.model, 'qwen-plus'); assert.equal(body.enable_search, true); assert.equal(body.include_tool_usage, true);
    assert.equal(body.search_options.forced_search, true); assert.equal(body.messages.length, 1);
    assert.equal(body.messages[0].role, 'user'); assert.ok(body.messages[0].content.includes('链式法则权威定义'));
    assert.equal(body.tools, undefined);
    return { statusCode: 200, body: JSON.stringify({ ...qwenAnswer(), search_info: { search_results: sources } }) };
  }, cancel() {} }, { getKey: () => 'anonymous-existing-key' });
  const result = await client.search(config, '链式法则权威定义');
  assert.equal(result.status, 'ok'); assert.deepEqual(result.sources, sources); assert.equal(requests, 1);
});

test('ordinary answer or provider ignoring the search flag is never reported as a web search', () => {
  const result = api.parseExistingWebSearch(JSON.stringify(qwenAnswer({})), false);
  assert.equal(result.status, 'unavailable'); assert.equal(result.text, ''); assert.deepEqual(result.sources, []);
  const confirmed = api.parseExistingWebSearch(JSON.stringify(qwenAnswer()), false);
  assert.equal(confirmed.status, 'ok'); assert.equal(confirmed.sources.length, 0); assert.match(confirmed.message, /没有返回/);
  const empty = api.parseExistingWebSearch(JSON.stringify({ ...qwenAnswer(), search_info: { search_results: [] } }), false);
  assert.equal(empty.status, 'unavailable');
});

test('Responses search uses same model and key, accepts only completed actual web calls and structured citations', async () => {
  const response = { status: 'completed', output: [
    { type: 'web_search_call', status: 'completed' },
    { type: 'message', content: [{ type: 'output_text', text: '查证后的摘要', annotations: [
      { type: 'url_citation', ...sources[0] }, { type: 'url_citation', url: 'javascript:alert(1)', title: 'invalid' }
    ] }] }
  ] };
  const client = new api.ExistingConnectionWebSearch({ send: async r => {
    assert.equal(r.url, 'https://fixture.invalid/v1/responses'); assert.equal(r.apiKey, 'anonymous-existing-key');
    const body = JSON.parse(r.body); assert.equal(body.model, 'gpt-4.1'); assert.deepEqual(body.tools, [{ type: 'web_search' }]);
    return { statusCode: 200, body: JSON.stringify(response) };
  }, cancel() {} }, { getKey: () => 'anonymous-existing-key' });
  assert.deepEqual((await client.search(searchConfig('gpt-4.1'), '定义出处')).sources, sources);
  assert.equal(api.parseExistingWebSearch(JSON.stringify({ ...response, output: response.output.slice(1) }), true).status, 'unavailable');
  assert.equal(api.parseExistingWebSearch(JSON.stringify({ ...response, status: 'incomplete' }), true).status, 'unavailable');
});

test('unsupported service, rejected query and HTTP failure do not switch providers, leak bodies or retry', async () => {
  let count = 0;
  const client = new api.ExistingConnectionWebSearch({ send: async () => { count++; return { statusCode: 400, body: 'secret-server-body' }; }, cancel() {} }, { getKey: () => 'anonymous-existing-key' });
  assert.equal((await client.search(searchConfig('unknown-model'), '定义')).status, 'unavailable'); assert.equal(count, 0);
  assert.equal((await client.search(searchConfig('qwen-plus'), 'x'.repeat(501))).status, 'unavailable'); assert.equal(count, 0);
  const error = await client.search(searchConfig('qwen-plus'), '定义'); assert.equal(count, 1);
  assert.ok(!JSON.stringify(error).includes('secret-server-body'));
});

test('source links survive persistence in message text and unsafe links are discarded', () => {
  const text = api.appendWebSources('讲解正文', sources.concat(sources, [{ title: 'bad', url: 'file:///secret' }]));
  assert.equal(api.tutoringReplyBody(text), '讲解正文'); assert.deepEqual(api.tutoringWebSources(text), sources);
  assert.equal(api.tutoringReplyBody('普通回答'), '普通回答');
  assert.deepEqual(api.tutoringWebSources('普通回答'), []);
});

test('real tutoring Agent chooses a search then progress update, and receives network failure as empty evidence', async () => {
  const initial = api.initialTutoringState();
  const progress = new api.TutoringTools(initial, async () => api.unavailableWebSearch('网关不支持联网'));
  let step = 0;
  const out = JSON.parse(await runGraph(JSON.stringify({ runId: 'r', sessionId: 's', userText: '请查资料解释', historyJson: '[]',
    toolsJson: JSON.stringify([api.tutoringProgressTool(), api.tutoringWebSearchTool()]) }), {
    complete: async m => {
      if (step++ === 0) return JSON.stringify({ status: 'tools', toolCalls: [call('web_search', { query: '定义出处' })] });
      if (step === 2) {
        assert.ok(JSON.parse(m).some(item => item.role === 'tool' && item.content.includes('empty')));
        return JSON.stringify({ status: 'tools', toolCalls: [call('update_learning_progress', { ...initial, phase: 'teaching' })] });
      }
      return JSON.stringify({ status: 'success', text: '这次未能联网核实，我们先讨论已有基础。' });
    }, execute: (n, a, id) => progress.execute(n, a, id), isCancelled: () => false
  }));
  assert.equal(out.status, 'completed'); assert.equal(out.toolCalls, 2); assert.equal(progress.changed, true);
  assert.match(progress.searchNotice, /网关/);
});

test('formal tutor dispatches built-in search through its existing connection and persists source metadata with the reply', async () => {
  const state = { ...api.initialTutoringState(), topic: '链式法则' };
  let teachingCalls = 0, searchCalls = 0;
  const service = new api.OpenAIChatService({ send: async request => {
    assert.equal(request.apiKey, 'anonymous-existing-key');
    const body = JSON.parse(request.body);
    if (body.enable_search) {
      searchCalls++;
      assert.equal(body.model, 'qwen-plus'); assert.equal(body.messages.length, 1);
      assert.ok(!JSON.stringify(body).includes('private-history'));
      return { statusCode: 200, body: JSON.stringify({ ...qwenAnswer(), search_info: { search_results: sources } }) };
    }
    const step = teachingCalls++;
    if (step === 0) return toolResponse(call('web_search', { query: '链式法则定义' }, 'lookup'));
    if (step === 1) {
      assert.ok(body.messages.some(m => m.role === 'tool' && m.tool_call_id === 'lookup' && m.content.includes(sources[0].url)));
      return toolResponse(call('update_learning_progress', { ...state, phase: 'checking' }, 'progress'));
    }
    return { statusCode: 200, body: JSON.stringify({ choices: [{ finish_reason: 'stop', message: { content: '我们先识别内外层函数。你认为哪个在里面？' } }] }) };
  }, cancel() {} }, { getKey: () => 'anonymous-existing-key' });
  const conversation = new api.AIConversation(service, () => ({ readTutoringState: async () => JSON.stringify(state) }), async () => ({ runGraph }));
  conversation.restore([{ role: 'user', content: 'private-history' }, { role: 'assistant', content: '上一轮讲解' }]);
  const result = await conversation.send(searchConfig('qwen-plus'), '请查资料后解释', '', 'lesson', false, undefined, true);
  assert.equal(result.status, 'success'); assert.equal(searchCalls, 1); assert.equal(teachingCalls, 3);
  assert.deepEqual(api.tutoringWebSources(result.text), sources); assert.equal(JSON.parse(result.tutoringStateJson).phase, 'checking');
});

test('disabled web permission omits search from the actual tutoring model request', async () => {
  const config = searchConfig('qwen-plus'); config.profiles[0].toolPermissions = { web_search: false };
  const state = api.initialTutoringState(); let step = 0;
  const service = new api.OpenAIChatService({ send: async request => {
    const body = JSON.parse(request.body);
    assert.equal(body.enable_search, undefined); assert.deepEqual(body.tools.map(t => t.function.name), ['search_course_knowledge', 'update_learning_progress']);
    if (step++ === 0) return toolResponse(call('update_learning_progress', state));
    return { statusCode: 200, body: JSON.stringify({ choices: [{ finish_reason: 'stop', message: { content: '先从基础开始。' } }] }) };
  }, cancel() {} }, { getKey: () => 'anonymous-existing-key' });
  const conversation = new api.AIConversation(service, () => ({ readTutoringState: async () => JSON.stringify(state) }), async () => ({ runGraph }));
  const result = await conversation.send(config, '解释导数', '', 'lesson', false, undefined, true);
  assert.equal(result.status, 'success'); assert.deepEqual(api.tutoringWebSources(result.text), []);
});
