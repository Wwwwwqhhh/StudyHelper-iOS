import assert from 'node:assert/strict';
import test from 'node:test';
import { readFile } from 'node:fs/promises';
import { stripTypeScriptTypes } from 'node:module';

const parts = [];
for (const path of ['models/AIConfigModels.ets', 'models/AIChatModels.ets', 'models/StudyModels.ets', 'mock/PrototypeData.ets',
  'services/AIConfigParser.ets', 'services/ChatAttachment.ets', 'services/OpenAIChatService.ets', 'services/CourseImportGuidance.ets', 'services/DemoChatService.ets', 'services/AIConversation.ets',
  'services/AIStudyContextService.ets', 'services/AITextEncoding.ets', 'services/CourseScheduleDate.ets', 'services/KnowledgeVisuals.ets', 'services/VoiceReply.ets',
  'agent/AgentModels.ets', 'agent/AgentModelBridge.ets', 'agent/AgentRuntimeService.ets',
  'agent/AgentToolRegistry.ets', 'agent/StudyQueryTools.ets', 'services/ExistingConnectionWebSearch.ets',
  'models/LearningNotebookModels.ets', 'agent/LearningNotebookTools.ets', 'services/KnowledgeCitations.ets', 'agent/KnowledgeTools.ets']) {
  try {
    parts.push((await readFile(new URL('../entry/src/main/ets/' + path, import.meta.url), 'utf8'))
      .replace(/^import\s+.*from\s+['"].*['"];?\r?\n/gm, ''));
  } catch (error) {
    if (error.code !== 'ENOENT') throw error;
  }
}
const moduleText = stripTypeScriptTypes(parts.join('\n'), { mode: 'transform' });
const { OpenAIChatService, AIConversation, parseAIConfig, createAIStudyContextText, createDemoCourses, decodeAIConfigUtf8, generateDemoReply, COURSE_TOOLS_ENABLE_HINT, validateChatAttachment } = await import(
  'data:text/javascript;base64,' + Buffer.from(`import {runGraph} from '${new URL('../tools/agent-runtime/src/graph.mjs',import.meta.url).href}';
const loadAgentGraph = async () => ({runGraph});
const getKnowledgeStore = () => undefined;\n`+moduleText).toString('base64'));
function config() {
  return { schemaVersion: 1, activeProfile: 'test', connectTimeoutMs: 1200, readTimeoutMs: 8000,
    profiles: [{ id: 'test', displayName: 'Test', provider: 'custom',
      protocol: 'openai-chat-completions', baseUrl: 'https://example.com/v1',
      model: 'example-model', credentialId: 'test-key', supportsAudioInput: false,
      supportsToolCalling: false }] };
}
const answer = text => ({ statusCode: 200, body: JSON.stringify({ choices: [
  { message: { role: 'assistant', content: text }, finish_reason: 'stop' }] }) });
function harness(response = answer('答案')) {
  const sent = [];
  let cancels = 0;
  const transport = { async send(request) { sent.push(request); return response; },
    cancel() { cancels++; } };
  const service = new OpenAIChatService(transport, { getKey(id) {
    return id === 'test-key' ? 'test-secret' : undefined;
  } });
  return { service, sent, get cancels() { return cancels; } };
}
test('real text service and conversation are provided', () => {
  assert.equal(typeof OpenAIChatService, 'function');
  assert.equal(typeof AIConversation, 'function');
});

test('a binary attachment uses the configured model and stays out of later requests', async () => {
  for (const [filename, part] of [
    ['课堂.png', { type: 'image_url', image_url: { url: 'data:image/png;base64,AQID' } }],
    ['报告.pdf', { type: 'file', file: { filename: '报告.pdf', file_data: 'data:application/pdf;base64,AQID' } }]
  ]) {
    const h = harness(answer('读完了'));
    const ready = config();
    ready.profiles[0].supportsToolCalling = true;
    ready.profiles[0].supportsImageInput = true;
    const conversation = new AIConversation(h.service);
    const result = await conversation.send(ready, '请概括附件', '', 'conversation', true, validateChatAttachment(filename, '', 'AQID'));
    assert.equal(result.status, 'success');
    const body = JSON.parse(h.sent[0].body);
    assert.equal(body.model, 'example-model');
    assert.equal(body.tools, undefined);
    assert.deepEqual(body.messages.at(-1).content, [{ type: 'text', text: '请概括附件' }, part]);
    ready.profiles[0].supportsToolCalling = false;
    await conversation.send(ready, '继续', '', 'conversation');
    assert.ok(!h.sent.at(-1).body.includes('AQID'));
    assert.ok(h.sent.at(-1).body.includes('读完了'));
  }
});

test('unconfirmed and text-only models refuse an image without making a request', async () => {
  for (const [model, capability, message] of [
    ['custom-text', undefined, /未确认/],
    ['deepseek-chat', undefined, /不支持/],
    ['qwen3.8-flash', false, /不支持/]
  ]) {
    const h = harness();
    const ready = config();
    ready.profiles[0].model = model;
    ready.profiles[0].supportsImageInput = capability;
    const result = await new AIConversation(h.service).send(ready, '看图', '', 'conversation', true,
      validateChatAttachment('题目.png', '', 'AQID'));
    assert.equal(result.errorCode, 'image_unsupported');
    assert.match(result.text, message);
    assert.equal(h.sent.length, 0);
  }
  const h = harness();
  const ready = config();
  ready.profiles[0].model = 'qwen3.8-flash';
  await new AIConversation(h.service).send(ready, '看图', '', 'conversation', true,
    validateChatAttachment('题目.png', '', 'AQID'));
  assert.equal(h.sent.length, 1);
});

test('Office uploads, asks Qwen Doc about the file, and requests deletion even after a model error', async () => {
  for (const name of ['课堂.docx', '讲义.ppt', '讲义.pptx']) {
    const ready = config();
    ready.profiles[0].baseUrl = 'https://maas.qianwenaiapi.com/compatible-mode/v1';
    ready.profiles[0].enableThinking = true;
    const sent = [];
    const service = new OpenAIChatService({ async send(request) {
      sent.push(request);
      if (request.upload) return { statusCode: 200, body: '{"id":"file-example"}' };
      if (request.method === 'DELETE') return { statusCode: 200, body: '{}' };
      return { statusCode: 400, body: '{}' };
    }, cancel() {} }, { getKey: () => 'test-secret' });
    const result = await new AIConversation(service).send(ready, '提取要点', '', 'conversation', true,
      validateChatAttachment(name, '', 'AQID'));
    assert.equal(result.errorCode, 'attachment_input');
    const [upload, completion, cleanup] = sent;
    assert.ok(upload.url.endsWith('/files'));
    assert.equal(upload.upload.filename, name);
    assert.equal(upload.upload.base64, 'AQID');
    const body = JSON.parse(completion.body);
    assert.equal(body.model, 'qwen-doc-turbo');
    assert.equal(body.enable_thinking, undefined);
    assert.deepEqual(body.messages[1], { role: 'system', content: 'fileid://file-example' });
    assert.equal(body.messages.at(-1).content, '提取要点');
    assert.equal(cleanup.method, 'DELETE');
    assert.ok(cleanup.url.endsWith('/files/file-example'));
  }
});

test('disabled course tools always explain the current top-right settings path for importing', async () => {
  const h=harness(answer('请到课表界面操作。'));
  const result=await new AIConversation(h.service).send(config(),'帮我导入课表','');
  assert.equal(result.status,'success');
  assert.ok(result.text.includes(COURSE_TOOLS_ENABLE_HINT));
  assert.match(result.text,/学伴右上角/);
  assert.match(result.text,/AI 连接设置/);
  assert.match(result.text,/AI 工具权限/);
  assert.equal(h.sent.length,0,'local settings guidance must not incur model requests');
});
test('course tool guidance is not duplicated and does not affect enabled tools or ordinary questions', async () => {
  const ready=config(); ready.profiles[0].supportsToolCalling=true;
  for(const [value,question,response] of [[ready,'导入课表功能怎么实现','正常回答'],[config(),'今天有什么课？','正常回答']]){
    const h=harness(answer(response));
    const result=await new AIConversation(h.service).send(value,question,'');
    assert.equal(result.text,response);
  }
  const h=harness(answer('正常回答'));
  const result=await new AIConversation(h.service).send(ready,'导入课表','');
  assert.match(result.text,/本次未发起导入/);
  assert.equal(h.sent.length,2);
  const disabled=await new AIConversation(h.service).send(config(),'识别课表','');
  assert.equal(disabled.text.split(COURSE_TOOLS_ENABLE_HINT).length,2);
});
test('demo import reply also explains enabling course tools after configuring a model', () => {
  assert.ok(generateDemoReply('导入课表',0,false,0).text.includes(COURSE_TOOLS_ENABLE_HINT));
  assert.match(generateDemoReply('导入课表',0,false,0).text,/保存连接/);
  assert.equal(generateDemoReply('今天有什么课？',0,false,0).text.includes(COURSE_TOOLS_ENABLE_HINT),false);
});

test('restored conversation sends saved successful pairs and reset excludes them', async () => {
  const h = harness();
  const conversation = new AIConversation(h.service);
  conversation.restore([{ role: 'user', content: '以前的问题' }, { role: 'assistant', content: '以前的回答' }]);
  await conversation.send(config(), '继续追问', '校园资料');
  const first = JSON.parse(h.sent[0].body).messages;
  assert.equal(first.some(m => m.content === '以前的问题'), true);
  assert.equal(first.some(m => m.content === '以前的回答'), true);
  conversation.reset();
  await conversation.send(config(), '新的会话', '校园资料');
  assert.equal(JSON.parse(h.sent[1].body).messages.some(m => m.content === '以前的问题'), false);
});
test('builds authenticated non-streaming request from selected configuration', async () => {
  const h = harness();
  const result = await h.service.complete(config(), [{ role: 'user', content: '问题' }]);
  assert.equal(result.status, 'success');
  assert.equal(result.text, '答案');
  assert.equal(h.sent.length, 1);
  const request = h.sent[0];
  assert.equal(request.url, 'https://example.com/v1/chat/completions');
  assert.equal(request.apiKey, 'test-secret');
  assert.equal(request.connectTimeoutMs, 1200);
  assert.equal(request.readTimeoutMs, 8000);
  const body = JSON.parse(request.body);
  assert.equal(body.model, 'example-model');
  assert.equal(body.stream, false);
  assert.equal(body.max_tokens, 1024);
  assert.deepEqual(body.messages, [{ role: 'user', content: '问题' }]);
  assert.equal(Object.hasOwn(body, 'enable_thinking'), false);
});
test('optional thinking setting survives config parsing and controls request', async () => {
  const value = config();
  value.profiles[0].enableThinking = false;
  const parsed = parseAIConfig(JSON.stringify(value));
  assert.equal(parsed.config.profiles[0].enableThinking, false);
  const h = harness();
  await h.service.complete(parsed.config, [{ role: 'user', content: '问题' }]);
  assert.equal(JSON.parse(h.sent[0].body).enable_thinking, false);
  value.profiles[0].enableThinking = 'false';
  assert.equal(parseAIConfig(JSON.stringify(value)).status, 'invalid');
});
for (const reason of ['unknown protocol', 'missing credential', 'missing profile']) {
  test(`${reason} fails before any request`, async () => {
    const value = config();
    if (reason === 'unknown protocol') value.profiles[0].protocol = 'anthropic-messages';
    if (reason === 'missing credential') value.profiles[0].credentialId = 'other-key';
    if (reason === 'missing profile') value.activeProfile = 'missing';
    const h = harness();
    assert.equal((await h.service.complete(value, [])).status, 'error');
    assert.equal(h.sent.length, 0);
  });
}
for (const statusCode of [401, 403, 429, 500]) {
  test(`HTTP ${statusCode} produces a safe failure without automatic retry`, async () => {
    const h = harness({ statusCode, body: 'secret-server-response' });
    const result = await h.service.complete(config(), []);
    assert.equal(result.status, 'error');
    assert.equal(result.text.includes('secret'), false);
    assert.equal(h.sent.length, 1);
  });
}
for (const body of ['{', 'null', '{}', '{"choices":null}', '{"choices":[null]}',
  '{"choices":[{"message":{"content":42}}]}', '{"choices":[{"message":{"content":" "}}]}',
  '{"choices":[{"message":{"content":null,"tool_calls":[{}]}}]}']) {
  test(`malformed or unsupported answer fails safely: ${body}`, async () => {
    const result = await harness({ statusCode: 200, body }).service.complete(config(), []);
    assert.equal(result.status, 'error');
  });
}
test('transport exception does not expose secrets', async () => {
  const service = new OpenAIChatService({ async send() { throw Error('test-secret'); },
    cancel() {} }, { getKey() { return 'test-secret'; } });
  const result = await service.complete(config(), []);
  assert.equal(result.status, 'error');
  assert.equal(result.text.includes('test-secret'), false);
});
test('voice replies are capped at 60 characters even when the model ignores the prompt', async () => {
  const original = '第一句。' + '后'.repeat(80);
  const h = harness(answer(original));
  const conversation = new AIConversation(h.service);
  const result = await conversation.send(config(), '介绍一下', '', 'conversation', false, undefined, false, 'regular', true);
  assert.equal(result.text, '第一句。');
  assert.equal((await conversation.send(config(), '展开说说', '')).text, original);
  const long = new AIConversation(harness(answer('😀'.repeat(80))).service);
  const clipped = await long.send(config(), '介绍一下', '', 'conversation', false, undefined, false, 'regular', true);
  assert.equal(clipped.text, '😀'.repeat(59) + '…');
});
test('only the current voice request gets the brief conversational instruction', async () => {
  const h = harness();
  const conversation = new AIConversation(h.service);
  await conversation.send(config(), '什么是 TCP', '', 'conversation', false, undefined, false, 'regular', true);
  await conversation.send(config(), '展开讲讲', '', 'conversation');
  const first = JSON.parse(h.sent[0].body).messages;
  const second = JSON.parse(h.sent[1].body).messages;
  assert.match(first[0].content, /实时语音聊天.*一到三句/);
  assert.equal(first.at(-1).content, '什么是 TCP');
  assert.ok(second.every(message => !message.content.includes('本轮是实时语音聊天')));
});
test('conversation includes system context and earlier successful turns', async () => {
  const h = harness();
  const conversation = new AIConversation(h.service);
  const ready = config(); ready.profiles[0].supportsToolCalling = true;
  await conversation.send(ready, '第一问', '课表上下文');
  await conversation.send(ready, '第二问', '更新课表');
  const messages = JSON.parse(h.sent[1].body).messages;
  assert.equal(messages[0].role, 'system');
  assert.equal(messages[0].content.includes('更新课表'), true);
  assert.deepEqual(messages.slice(1), [ { role: 'user', content: '第一问' },
    { role: 'assistant', content: '答案' }, { role: 'user', content: '第二问' } ]);
});
test('failed turns do not contaminate future model history', async () => {
  const requests = [];
  const service = new OpenAIChatService({ async send(request) {
    requests.push(JSON.parse(request.body));
    return requests.length === 1 ? { statusCode: 500, body: '' } : answer('回复');
  }, cancel() {} }, { getKey() { return 'test-secret'; } });
  const conversation = new AIConversation(service);
  await conversation.send(config(), '失败问题', '');
  await conversation.send(config(), '重试问题', '');
  assert.deepEqual(requests[1].messages.slice(1), [{ role: 'user', content: '重试问题' }]);
});
test('only six previous turns enter a bounded history', async () => {
  const h = harness();
  const conversation = new AIConversation(h.service);
  for (let i = 0; i < 9; i++) await conversation.send(config(), `问题${i}`, '');
  const messages = JSON.parse(h.sent[8].body).messages;
  assert.equal(messages.length, 14);
  assert.equal(messages[1].content, '问题2');
  assert.equal(messages.at(-1).content, '问题8');
});
test('reset cancels transport and ignores old reply while a new turn is active', async () => {
  const pending = [];
  let cancels = 0;
  const service = new OpenAIChatService({ send(request) {
    return new Promise(resolve => pending.push({ request, resolve }));
  }, cancel() { cancels++; } }, { getKey() { return 'test-secret'; } });
  const conversation = new AIConversation(service);
  const old = conversation.send(config(), '旧问题', '');
  assert.equal((await conversation.send(config(), '重复问题', '')).status, 'busy');
  await new Promise(resolve=>setImmediate(resolve));
  conversation.reset();
  const fresh = conversation.send(config(), '新问题', '');
  await new Promise(resolve=>setImmediate(resolve));
  pending[0].resolve(answer('过期回复'));
  assert.equal((await old).status, 'cancelled');
  assert.equal(conversation.isBusy(), true);
  pending[1].resolve(answer('新回复'));
  assert.equal((await fresh).text, '新回复');
  assert.equal(conversation.isBusy(), false);
  assert.equal(cancels, 1);
  assert.deepEqual(JSON.parse(pending[1].request.body).messages.slice(1),
    [{ role: 'user', content: '新问题' }]);
});

test('long task lists preserve exact count and omission flag within valid JSON budget', () => {
  const tasks = Array.from({ length: 100 }, (_, i) => ({ id: `manual-${1791500000000 + i}`,
    title: '题'.repeat(60), course: '我的学习清单', deadline: '未设置截止时间', done: false }));
  const courses = createDemoCourses();
  const text = createAIStudyContextText(courses, tasks);
  assert.equal(text.length <= 8000, true);
  const value = JSON.parse(text);
  assert.equal(value.remainingTaskCount, 100);
  assert.equal(value.tasksTruncated, true);
  assert.equal(value.tasks.length < 50, true);
  assert.equal(value.courses.length, 5);
  assert.equal(tasks.length, 100);
});
test('small complete lists remain complete and count completed tasks correctly', () => {
  const tasks = [{ id: 'a', title: '复习', course: '', deadline: '', done: true },
    { id: 'b', title: '阅读', course: '', deadline: '', done: false }];
  const value = JSON.parse(createAIStudyContextText([], tasks));
  assert.equal(value.remainingTaskCount, 1);
  assert.equal(value.tasksTruncated, false);
  assert.deepEqual(value.tasks, tasks);
});

test('UTF-8 config decoder handles Chinese, astral characters and optional BOM', () => {
  const source = '{"name":"学伴📚"}';
  assert.equal(decodeAIConfigUtf8(new TextEncoder().encode(source)), source);
  assert.equal(decodeAIConfigUtf8(new Uint8Array([239, 187, 191,
    ...new TextEncoder().encode(source)])), source);
});
for (const bytes of [[0xc0, 0x80], [0xed, 0xa0, 0x80], [0xe4, 0xb8],
  [0xf4, 0x90, 0x80, 0x80], [0x80], [0xe4, 0x20, 0xad]]) {
  test(`UTF-8 config decoder rejects invalid bytes ${bytes}`, () => {
    assert.throws(() => decodeAIConfigUtf8(new Uint8Array(bytes)));
  });
}
