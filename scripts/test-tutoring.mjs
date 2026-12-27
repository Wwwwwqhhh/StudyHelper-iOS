import assert from 'node:assert/strict';
import test from 'node:test';
import { readFile } from 'node:fs/promises';
import { stripTypeScriptTypes } from 'node:module';
import { runGraph } from '../tools/agent-runtime/src/graph.mjs';
import { api, testConfig, toolResponse, call } from './course-agent-test-api.mjs';

const paths = ['services/ExistingConnectionWebSearch.ets', 'models/AIChatModels.ets', 'models/TutoringModels.ets', 'agent/TutoringTools.ets', 'services/TutoringPrompt.ets'];
const source = (await Promise.all(paths.map(async p => (await readFile(new URL('../entry/src/main/ets/' + p, import.meta.url), 'utf8'))
  .replace(/^import\s+.*from\s+['"].*['"];?\r?\n/gm, '')))).join('\n');
const { TutoringTools, tutoringProgressTool, initialTutoringState, parseTutoringState, tutoringPrompt } =
  await import('data:text/javascript;base64,' + Buffer.from(stripTypeScriptTypes(source, { mode: 'transform' })).toString('base64'));

test('real Agent graph autonomously records progress before returning a short teaching turn', async () => {
  const initial = initialTutoringState();
  const tool = new TutoringTools(initial);
  let calls = 0;
  const progress = { ...initial, topic: '链式法则', foundation: '已学导数', currentPoint: '复合函数', phase: 'checking' };
  const result = JSON.parse(await runGraph(JSON.stringify({ runId: 'r', sessionId: 's', userText: '我有导数基础，想理解链式法则',
    historyJson: JSON.stringify([{ role: 'system', content: tutoringPrompt(initial) }]), toolsJson: JSON.stringify([tutoringProgressTool()]) }), {
    complete: async (messagesJson, toolsJson) => {
      assert.equal(JSON.parse(toolsJson)[0].function.name, 'update_learning_progress');
      if (calls++ === 0) return JSON.stringify({ status: 'tools', toolCalls: [{ id: 'p', type: 'function',
        function: { name: 'update_learning_progress', arguments: JSON.stringify(progress) } }] });
      assert.ok(JSON.parse(messagesJson).some(m => m.role === 'tool' && m.tool_call_id === 'p'));
      return JSON.stringify({ status: 'success', text: '复合函数像两道加工工序。比如 sin(x²)，先平方再取正弦。这里内层函数是什么？' });
    }, execute: (name, args, id) => tool.execute(name, args, id), isCancelled: () => false
  }));
  assert.equal(result.status, 'completed');
  assert.equal(result.toolCalls, 1);
  assert.equal(tool.state.currentPoint, '复合函数');
  assert.equal(tool.state.phase, 'checking');
  assert.equal(initial.currentPoint, '', 'candidate updates do not mutate the saved starting record');
});

test('progress rejects malformed and oversized model arguments', async () => {
  for (const change of [{ phase: 'mastered_forever' }, { topic: 'x'.repeat(1001) }, { reviewPoints: [null] }, { coveredPoints: Array(31).fill('x') }]) {
    assert.throws(() => parseTutoringState(JSON.stringify({ ...initialTutoringState(), ...change })));
  }
  const tool = new TutoringTools(initialTutoringState());
  await assert.rejects(tool.execute('unregistered', '{}', 'x'));
  assert.equal(tool.changed, false);
});

test('ended lessons retain a resumable summary and review points', () => {
  const value = { ...initialTutoringState(), phase: 'ended', topic: '链式法则', coveredPoints: ['复合函数'],
    reviewPoints: ['内外层求导次序'], summary: '已讨论复合函数，下一次从内外层求导继续。' };
  const restored = parseTutoringState(JSON.stringify(value));
  assert.deepEqual(restored, value);
  assert.ok(tutoringPrompt(restored).includes(restored.summary));
});

test('real graph can repair invalid progress without aborting the teaching turn', async () => {
  const tool = new TutoringTools(initialTutoringState());
  let count = 0;
  const result = JSON.parse(await runGraph(JSON.stringify({runId:'repair',sessionId:'s',userText:'检查我的答案',historyJson:'[]',toolsJson:JSON.stringify([tutoringProgressTool()])}), {
    complete: async messages => {
      count++;
      if(count===2) {
        assert.equal(tool.changed,false);
        assert.ok(JSON.parse(messages).some(m=>m.role==='tool'&&JSON.parse(m.content).status==='empty'));
      }
      if(count<3) return JSON.stringify({status:'tools',toolCalls:[{id:'p'+count,type:'function',function:{name:'update_learning_progress',arguments:JSON.stringify(count===1?{phase:'checking'}:{...initialTutoringState(),phase:'reviewing'})}}]});
      return JSON.stringify({status:'success',text:'已核对作答。'});
    }, execute:(name,args,id)=>tool.execute(name,args,id),isCancelled:()=>false
  }));
  assert.equal(result.status,'completed');assert.equal(count,3);assert.equal(tool.changed,true);assert.equal(tool.state.phase,'reviewing');
});

test('formal tutoring path uses existing connection, restored progress and internal Agent tool only', async () => {
  const progress = { ...initialTutoringState(), topic: '复合函数', foundation: '导数', currentPoint: '内层与外层', phase: 'reviewing', reviewPoints: ['内外层顺序'] };
  let count = 0;
  const service = new api.OpenAIChatService({ send: async request => {
    const body = JSON.parse(request.body);
    assert.equal(body.max_tokens, 2600);
    assert.deepEqual(body.tools.map(t => t.function.name), ['search_course_knowledge', 'update_learning_progress', 'web_search']);
    assert.ok(body.messages[0].content.includes('链式法则'));
    if (count++ === 0) return toolResponse(call('update_learning_progress', progress));
    return { statusCode: 200, body: JSON.stringify({ choices: [{ finish_reason: 'stop', message: { content: '先别急，平方在里面，正弦在外面。你能先指出内层吗？' } }] }) };
  }, cancel() {} }, { getKey: () => 'anonymous-test-key' });
  const repository = { readTutoringState: async () => JSON.stringify({ ...initialTutoringState(), topic: '链式法则' }) };
  const conversation = new api.AIConversation(service, () => repository, async () => ({ runGraph }));
  const result = await conversation.send(testConfig(), '我把外层当成x²了', '', 'lesson', false, undefined, true);
  assert.equal(result.status, 'success');
  assert.equal(JSON.parse(result.tutoringStateJson).phase, 'reviewing');
  assert.equal(JSON.parse(result.tutoringStateJson).reviewPoints[0], '内外层顺序');
});

test('cancelling during progress restore cannot start a late teaching request', async () => {
  let restore;
  let requests = 0;
  const service = new api.OpenAIChatService({ send: async () => { requests++; throw Error('late model request'); }, cancel() {} }, { getKey: () => 'anonymous-test-key' });
  const conversation = new api.AIConversation(service, () => ({ readTutoringState: () => new Promise(resolve => { restore = resolve; }) }));
  const pending = conversation.send(testConfig(), '继续学习', '', 'lesson', false, undefined, true);
  conversation.reset();
  restore(undefined);
  assert.equal((await pending).status, 'cancelled');
  assert.equal(requests, 0);
  assert.equal(conversation.isBusy(), false);
});

test('exam mode sends question-first diagnosis rules and saves only its own learning progress',async()=>{
  let calls=0;
  const state={...initialTutoringState(),topic:'极限',reviewPoints:['左右极限'],phase:'reviewing'};
  const service=new api.OpenAIChatService({send:async request=>{
    const body=JSON.parse(request.body);assert.equal(body.max_tokens,1300);
    const prompt=body.messages[0].content;
    assert.match(prompt,/当前模式是“考前复习”/);assert.match(prompt,/直接出1—2道诊断题/);
    assert.match(prompt,/明确说不会/);assert.match(prompt,/相似题检验/);
    assert.doesNotMatch(prompt,/450—900/);
    assert.deepEqual(body.tools.map(t=>t.function.name),['search_course_knowledge','update_learning_progress','web_search']);
    if(calls++===0)return toolResponse(call('update_learning_progress',state));
    return {statusCode:200,body:JSON.stringify({choices:[{finish_reason:'stop',message:{content:'请先判断这个分段函数在零点的左右极限。'}}]})};
  },cancel(){}},{getKey:()=> 'anonymous-test-key'});
  const reads=[];
  const conversation=new api.AIConversation(service,()=>({readTutoringState:async id=>{reads.push(id);return JSON.stringify(initialTutoringState())}}),async()=>({runGraph}));
  const result=await conversation.send(testConfig(),'我想复习函数极限','','exam-session',false,undefined,true,'exam');
  assert.equal(result.status,'success');assert.deepEqual(reads,['exam-session']);
  assert.deepEqual(JSON.parse(result.tutoringStateJson),state);assert.equal(calls,2);
});

test('deep mode explains principles, derivations and boundaries while both learning strategies keep search and evidence rules',()=>{
  const deep=tutoringPrompt(initialTutoringState(),'deep');
  assert.match(deep,/当前模式是“深度学习”/);assert.match(deep,/分步推导/);assert.match(deep,/适用边界/);
  assert.match(deep,/450—900/);assert.doesNotMatch(deep,/优先出题/);
  for(const mode of ['exam','deep']){
    const prompt=tutoringPrompt(initialTutoringState(),mode);
    assert.match(prompt,/update_learning_progress/);assert.match(prompt,/web_search/);
    assert.match(prompt,/不能编造正确率/);assert.match(prompt,/用户说结束时停止提新问题/);
    assert.match(prompt,/不得声称已经搜索网页/);
  }
});

function teachingReply(text='先理解内层与外层，再一步一步求导。') {
  return {statusCode:200,body:JSON.stringify({choices:[{finish_reason:'stop',message:{content:text}}]})};
}
test('missing progress receives one forced repair without regenerating the original answer',async()=>{
  const state={...initialTutoringState(),topic:'链式法则',phase:'teaching'};let requests=0;
  const original='先理解内层与外层，再一步一步求导。';
  const service=new api.OpenAIChatService({send:async request=>{
    const body=JSON.parse(request.body);
    if(++requests===1)return teachingReply(original);
    assert.equal(requests,2);assert.equal(body.tool_choice.function.name,'update_learning_progress');
    assert.deepEqual(body.tools.map(t=>t.function.name),['update_learning_progress']);
    assert.ok(body.messages.some(m=>m.role==='assistant'&&m.content===original));
    return toolResponse(call('update_learning_progress',state));
  },cancel(){}},{getKey:()=> 'anonymous-test-key'});
  const conversation=new api.AIConversation(service,()=>({readTutoringState:async()=>JSON.stringify(initialTutoringState())}),async()=>({runGraph}));
  const result=await conversation.send(testConfig(),'讲解链式法则','','lesson',false,undefined,true,'deep');
  assert.equal(result.status,'success');assert.equal(result.text,original);
  assert.deepEqual(JSON.parse(result.tutoringStateJson),state);assert.equal(requests,2);
});

for(const failure of ['text','wrong-tool','invalid-progress','http','exception']) {
  test('failed progress repair keeps the existing answer without fabricated progress: '+failure,async()=>{
    let requests=0;
    const service=new api.OpenAIChatService({send:async()=>{
      if(++requests===1)return teachingReply();
      if(failure==='text')return teachingReply('我会记录进度');
      if(failure==='wrong-tool')return toolResponse(call('query_schedule',{}));
      if(failure==='invalid-progress')return toolResponse(call('update_learning_progress',{phase:'made-up'}));
      if(failure==='exception')throw Error('simulated connection failure');
      return {statusCode:400,body:'{"error":{"message":"unsupported tool choice"}}'};
    },cancel(){}},{getKey:()=> 'anonymous-test-key'});
    const conversation=new api.AIConversation(service,()=>({readTutoringState:async()=>JSON.stringify(initialTutoringState())}),async()=>({runGraph}));
    const result=await conversation.send(testConfig(),'请详细讲解','','lesson',false,undefined,true,'deep');
    assert.equal(result.status,'success');assert.match(result.text,/先理解内层与外层/);
    assert.match(result.text,/本轮学习进度未更新/);assert.equal(result.tutoringStateJson,undefined);
    assert.equal(result.learningMistakesJson,undefined);assert.equal(requests,2);
    assert.equal(conversation.isBusy(),false);
  });
}

test('cancellation during forced repair cancels its HTTP request and discards the late answer',async()=>{
  let requests=0,finish,cancelled=0;
  const service=new api.OpenAIChatService({send:async()=>{
    if(++requests===1)return teachingReply();
    return new Promise(resolve=>{finish=resolve});
  },cancel(){cancelled++}},{getKey:()=> 'anonymous-test-key'});
  const conversation=new api.AIConversation(service,()=>({readTutoringState:async()=>JSON.stringify(initialTutoringState())}),async()=>({runGraph}));
  const pending=conversation.send(testConfig(),'请讲解','','lesson',false,undefined,true,'deep');
  for(let i=0;i<100&&!finish;i++)await new Promise(resolve=>setImmediate(resolve));
  assert.equal(typeof finish,'function');conversation.reset();assert.equal(cancelled,1);
  finish(toolResponse(call('update_learning_progress',initialTutoringState())));
  const result=await pending;assert.equal(result.status,'cancelled');assert.equal(result.tutoringStateJson,undefined);
});
