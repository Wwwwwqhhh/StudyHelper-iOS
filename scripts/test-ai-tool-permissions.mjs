import assert from 'node:assert/strict';
import test from 'node:test';
import { api, testConfig, scriptedModel, call, toolResponse, sampleSnapshot } from './course-agent-test-api.mjs';
import { runGraph } from '../tools/agent-runtime/src/graph.mjs';

test('legacy profiles retain permissions and explicit tool choices survive copying without sharing state', () => {
  const config = testConfig(), profile = config.profiles[0];
  assert.equal(api.isAIToolAllowed(profile, 'query_schedule'), true);
  assert.equal(api.isAIToolAllowed(profile, 'unknown'), false);
  profile.toolPermissions = { query_schedule: false, query_homework: true };
  const parsed = api.parseAIConfig(JSON.stringify(config));
  assert.equal(parsed.status, 'configured');
  assert.equal(api.isAIToolAllowed(parsed.config.profiles[0], 'query_schedule'), false);
  const copied = api.copyAIConfig(parsed.config);
  copied.profiles[0].toolPermissions.query_homework = false;
  assert.equal(parsed.config.profiles[0].toolPermissions.query_homework, true);
  profile.supportsToolCalling = false;
  assert.equal(api.isAIToolAllowed(profile, 'query_homework'), false);
  for (const invalid of [null, [], { query_homework: 'yes' }, { unknown: true }]) {
    profile.toolPermissions = invalid;
    assert.equal(api.parseAIConfig(JSON.stringify(config)).status, 'invalid');
  }
});

test('registry withholds revoked tools before execution and suppresses results revoked during a pending read', async () => {
  let allowed = true, runs = 0, release;
  const registry = new api.AgentToolRegistry(() => allowed);
  const definition = api.studyQueryDefinitions()[0];
  registry.register(definition, { async execute() { runs++; await new Promise(resolve => { release = resolve; }); return 'private result'; } });
  allowed = false;
  assert.match(await registry.execute('query_schedule', '{}', 'test'), /权限已关闭/);
  assert.equal(runs, 0);
  const blocked = new api.AgentToolRegistry(() => false);
  blocked.register(definition, { async execute() { throw Error('must not execute'); } });
  assert.deepEqual(blocked.definitions(), []);
  allowed = true;
  const pending = registry.execute('query_schedule', '{}', 'test');
  allowed = false; release();
  const result = await pending;
  assert.match(result, /权限已关闭/);
  assert.ok(!result.includes('private result'));
});

test('chat omits disabled tools and local homework context from the actual model request', async () => {
  const config = testConfig();
  config.profiles[0].toolPermissions = { query_homework: false, open_homework_sync: false };
  const model = scriptedModel(() => ({statusCode:200,body:JSON.stringify({choices:[{message:{content:'回答'},finish_reason:'stop'}]})}));
  const conversation = new api.AIConversation(model.service);
  await conversation.send(config, '你能做什么', 'private homework context');
  assert.deepEqual(model.requests[0].tools.map(tool => tool.function.name), ['search_course_knowledge', 'query_learning_notebook', 'query_schedule']);
  assert.ok(!JSON.stringify(model.requests[0].messages).includes('private homework context'));
});

test('a delayed model call cannot execute a query revoked after the request started', async () => {
  let allowed = true, reads = 0;
  const tool = call('query_homework', { done: 'all', course: '' });
  const model = scriptedModel((_body, round) => {
    if (round === 1) { allowed = false; return toolResponse(tool); }
    return { statusCode: 200, body: JSON.stringify({ choices: [{ message: { content: '权限已关闭' }, finish_reason: 'stop' }] }) };
  });
  const repository = { async listTasks() { reads++; return []; } };
  const conversation = new api.AIConversation(model.service, () => repository, async () => ({runGraph}), () => allowed);
  const result = await conversation.send(testConfig(), '查询作业', '');
  assert.equal(reads, 0);
  assert.match(result.text, /权限已关闭/);
});

test('disabled course-import permission rejects the recognition entry before the model sees the webpage', async () => {
  const config = testConfig();
  config.profiles[0].toolPermissions = { open_course_import: false };
  let requests = 0;
  const service = new api.CourseAgentService({ async complete() { requests++; throw Error('must not upload'); } });
  const result = await service.recognize(config, sampleSnapshot(), () => {});
  assert.equal(result.status, 'error');
  assert.match(result.text, /AI 工具权限/);
  assert.equal(requests, 0);
});
