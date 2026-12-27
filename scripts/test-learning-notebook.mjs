import test from 'node:test';
import assert from 'node:assert/strict';
import {DatabaseSync} from 'node:sqlite';
import {api,testConfig,toolResponse,call} from './course-agent-test-api.mjs';
import {runGraph} from '../tools/agent-runtime/src/graph.mjs';

const question='计算 2+2 的结果？';
const draft=(change={})=>({subject:'高等数学',title:'基础计算',question,userAnswer:'3',answer:'4',explanation:'2与2相加等于4，回答3少算了1。',knowledgePoints:['加法'],verdict:'wrong',...change});
const selection=(change={})=>({sourceIndex:0,subject:'大学物理',title:'传送带能量',correctAnswer:'B，Q等于动能增量',explanation:'无初速加速至共速时，两段位移相同，因此热量等于物体动能增量。',knowledgePoints:['摩擦生热'],verdict:'wrong',...change});

test('notebook provenance displays answer time and chat type and migrates existing source IDs',async()=>{
 for(const [mode,label] of [['exam','考前复习'],['deep','深度学习']]) {
  const h=await harness();try{
   const time=new Date(2026,11,3,9,16).getTime();
   h.db.prepare('UPDATE messages SET created_at=? WHERE session_id=? AND id=2').run(time,h.session);
   h.db.prepare('UPDATE app_state SET value=? WHERE key=?').run(mode,'chat-mode:'+h.session);
   await h.save();const store=h.repository.wrongQuestions();let q=(await store.listQuestions((await store.listFolders())[0].id))[0];
   assert.match(q.notes,new RegExp('来源会话：2026-12-03 09:16 · '+label));assert.ok(!q.notes.includes(h.session));assert.doesNotMatch(q.notes,/，消息：2/);
   const old='自己的说明\n来源会话：'+h.session+'，消息：2\n结尾说明';
   await store.updateNotes(q.id,old);h.db.prepare("DELETE FROM app_state WHERE key='wrong-learning-source-label-v1'").run();
   await h.repository.initialize([]);q=await store.readQuestion(q.id);
   assert.match(q.notes,/^自己的说明/);assert.match(q.notes,/结尾说明$/);assert.match(q.notes,new RegExp('09:16 · '+label));
   await h.repository.initialize([]);assert.equal((await store.readQuestion(q.id)).notes,q.notes);
  }finally{h.db.close()}
 }
});

test('deleted source conversations use a clear fallback without inventing a chat type',async()=>{
 const h=await harness();try{
  await h.save();const store=h.repository.wrongQuestions();const q=(await store.listQuestions((await store.listFolders())[0].id))[0];
  await store.updateNotes(q.id,'说明\n来源会话：session-missing，消息：99');
  h.db.prepare("DELETE FROM app_state WHERE key='wrong-learning-source-label-v1'").run();await h.repository.initialize([]);
  const updated=await store.readQuestion(q.id);assert.match(updated.notes,/收录于.*原会话已删除/);assert.doesNotMatch(updated.notes,/session-missing|消息：99|考前复习|深度学习/);
 }finally{h.db.close()}
});

const harmonyTwoQuestions='## 物理第一轮诊断\n请按“1A、2B”作答。\n\n**第1题（单选）关于牛顿第三定律的正确说法是：**\nA. 作用在同一物体\nB. 作用在不同物体\nC. 先有作用力\nD. 可以相互抵消\n\n---\n\n**第2题（单选）质量2kg物体从静止下落5m，g=10m/s²，动能为：**\nA. 20J\nB. 50J\nC. 100J\nD. 200J';

test('Harmony two-question format creates independent sources and retains compact lowercase answers',async()=>{
  const tool=new api.LearningNotebookTools(async()=> '{}','1a2b',[harmonyTwoQuestions,'1a2b']);
  const sources=JSON.parse(tool.sourceContext()).questions;
  assert.match(sources[0].question,/^\*\*第1题/);assert.match(sources[1].question,/^\*\*第2题/);
  assert.doesNotMatch(sources[0].question,/第2题/);
  tool.applyReview(JSON.stringify({verdict:'wrong',feedback:'第1题应选B，第2题应选C。',mistakes:[selection({sourceIndex:0,correctAnswer:'B，不同物体'}),selection({sourceIndex:1,correctAnswer:'C，100J'})]}));
  assert.equal(tool.drafts.length,2);assert.ok(tool.drafts.every(item=>item.userAnswer==='1a2b'));
  const h=await harness();try{
    h.db.prepare('UPDATE messages SET text=? WHERE session_id=? AND id=1').run(harmonyTwoQuestions,h.session);
    h.db.prepare('UPDATE messages SET text=? WHERE session_id=? AND id=2').run('1a2b',h.session);
    await h.save(tool.drafts);
    assert.equal(h.db.prepare('SELECT count(*) n FROM wrong_questions').get().n,2);
    assert.equal(h.db.prepare('SELECT count(*) n FROM wrong_attempts WHERE correct=0').get().n,2);
  }finally{h.db.close()}
});

test('multi-question answer formatting may vary but answers cannot be assigned to the wrong question',()=>{
  api.validateLearningEvidence(draft({question:harmonyTwoQuestions,userAnswer:'1A、2B'}),'1a2b',[harmonyTwoQuestions]);
  const second=harmonyTwoQuestions.slice(harmonyTwoQuestions.indexOf('**第2题'));
  api.validateLearningEvidence(draft({question:second,userAnswer:'B'}),'1a2b',[harmonyTwoQuestions]);
  api.validateLearningEvidence(draft({question:second,userAnswer:'2B'}),'1a2b',[harmonyTwoQuestions]);
  assert.throws(()=>api.validateLearningEvidence(draft({question:second,userAnswer:'a'}),'1a2b',[harmonyTwoQuestions]),/真实文字/);
  assert.throws(()=>api.validateLearningEvidence(draft({question:second,userAnswer:'1A'}),'1a2b',[harmonyTwoQuestions]),/真实文字/);
});

test('invalid two-question review receives one correction and both original questions commit together',async()=>{
  const h=await harness();try{
    h.db.prepare('UPDATE messages SET text=? WHERE session_id=? AND id=1').run(harmonyTwoQuestions,h.session);
    h.db.prepare('UPDATE messages SET text=? WHERE session_id=? AND id=2').run('1a2b',h.session);
    let count=0;
    const service=new api.OpenAIChatService({send:async request=>{
      count++;
      if(count===1)return toolResponse(call('update_learning_progress',JSON.parse(h.state),'p'));
      if(count===2)return {statusCode:200,body:JSON.stringify({choices:[{finish_reason:'stop',message:{content:'两题都答错，下一题。'}}]})};
      const body=JSON.parse(request.body);assert.equal(body.tool_choice.function.name,'review_learning_answer');
      if(count===3)return toolResponse(call('review_learning_answer',{verdict:'wrong',feedback:'两题均错',mistakes:[selection({sourceIndex:99})]},'bad'));
      assert.equal(count,4);assert.ok(body.messages.some(m=>m.role==='tool'&&m.tool_call_id==='bad'&&m.content.includes('题目编号无效')));
      return toolResponse(call('review_learning_answer',{verdict:'wrong',feedback:'第1题B，第2题C。',mistakes:[selection({sourceIndex:0,correctAnswer:'B，不同物体'}),selection({sourceIndex:1,correctAnswer:'C，100J'})]},'fixed'));
    },cancel(){}},{getKey:()=> 'anonymous-test-key'});
    const conversation=new api.AIConversation(service,()=>h.repository,async()=>({runGraph}));
    conversation.restore([{role:'user',content:'大物'},{role:'assistant',content:harmonyTwoQuestions}]);
    const result=await conversation.send(testConfig(),'1a2b','',h.session,false,undefined,true,'exam');
    assert.equal(result.status,'success');assert.equal(count,4);assert.match(result.text,/本轮2道/);
    await h.repository.completeTurn(h.session,2,{id:3,role:'assistant',text:result.text},true,0,false,result.tutoringStateJson,result.learningMistakesJson);
    assert.equal(h.db.prepare('SELECT count(*) n FROM wrong_questions').get().n,2);
    assert.equal(h.db.prepare('SELECT count(*) n FROM wrong_attempts WHERE correct=0').get().n,2);
  }finally{h.db.close()}
});

test('focused learning bootstrap with long historical analysis does not count old mistakes as a new answer',async()=>{
  const h=await harness();try{
    let count=0;
    const service=new api.OpenAIChatService({send:async request=>{
      const body=JSON.parse(request.body);
      assert.ok(body.tools.every(tool=>!['record_learning_mistake','review_learning_answer'].includes(tool.function.name)));
      if(++count===1)return toolResponse(call('update_learning_progress',JSON.parse(h.state),'p'));
      return {statusCode:200,body:JSON.stringify({choices:[{finish_reason:'stop',message:{content:'先看本题公式，再逐步计算。'}}]})};
    },cancel(){}},{getKey:()=> 'anonymous-test-key'});
    const conversation=new api.AIConversation(service,()=>h.repository,async()=>({runGraph}));
    const result=await conversation.send(testConfig(),'请围绕下面这道错题开展专项学习。这是历史错题，'+('历史解法'.repeat(600)),'',h.session,false,undefined,true,'deep');
    assert.equal(result.status,'success');assert.equal(count,2);assert.equal(result.learningMistakesJson,undefined);
    assert.doesNotMatch(result.text,/未自动收录/);assert.equal(h.db.prepare('SELECT count(*) n FROM wrong_attempts').get().n,0);
  }finally{h.db.close()}
});
async function harness(){
  const db=new DatabaseSync(':memory:');
  const port={execute:async(s,a)=>db.prepare(s).run(...a),query:async(s,a)=>db.prepare(s).all(...a),begin:async()=>db.exec('BEGIN'),commit:async()=>db.exec('COMMIT'),rollback:async()=>db.exec('ROLLBACK')};
  const repository=new api.StudyRepository(port);await repository.initialize([]);
  const session=await repository.createSession('cloud','fixture-tools',[{id:1,role:'assistant',text:question}],true,'','exam');
  await repository.appendUserMessage(session.session.id,{id:2,role:'user',text:'3'});
  const state=await repository.readTutoringState(session.session.id);
  const save=(items=[draft()],id=2)=>repository.completeTurn(session.session.id,id,{id:id+1,role:'assistant',text:'答案是4，少算了1。'},true,0,false,state,JSON.stringify(items));
  return {db,port,repository,session:session.session.id,state,save};
}

test('record tool stages real evidence only, deduplicates within a turn and does not write',async()=>{
  let reads=0;
  const tool=new api.LearningNotebookTools(async()=>{reads++;return '{}'},'3',[question]);
  await tool.execute('record_learning_mistake',JSON.stringify(draft()),'r');
  await tool.execute('record_learning_mistake',JSON.stringify(draft()),'r');
  assert.equal(tool.drafts.length,1);assert.equal(reads,0);
  await assert.rejects(tool.execute('record_learning_mistake',JSON.stringify(draft({question:'从未讨论过的题目'})),'r'),/真实文字/);
  await assert.rejects(tool.execute('record_learning_mistake',JSON.stringify(draft({userAnswer:'5'})),'r'),/真实文字/);
  assert.throws(()=>api.parseLearningMistake(JSON.stringify(draft({verdict:'correct'}))),/明确答错/);
  assert.throws(()=>api.parseLearningMistakes(JSON.stringify(Array(4).fill(draft()))),/最多/);
});

test('source IDs preserve lowercase answers and the original Markdown/LaTeX question without model copying',async()=>{
  const original='先复习一下功和能。\n\n**题：功能关系深化**\n质量为 $m$ 的物体无初速放上传送带，加速至 $v$。关于 $Q$ 和 $E_k$：\nA. $Q>E_k$\nB. $Q=E_k$\nC. $Q<E_k$';
  const tool=new api.LearningNotebookTools(async()=> '{}','a',[original,'a']);
  const context=JSON.parse(tool.sourceContext());assert.equal(context.currentAnswer,'a');
  assert.match(context.questions[0].question,/^\*\*题：功能关系深化/);
  await tool.execute('record_learning_mistake',JSON.stringify(selection()),'m');
  assert.equal(tool.drafts[0].userAnswer,'a');assert.equal(tool.drafts[0].question,context.questions[0].question);
  assert.doesNotMatch(tool.drafts[0].question,/先复习/);
  api.validateLearningEvidence({...tool.drafts[0],userAnswer:'A'},'a',[original]);
});

test('source-ID review validates IDs and batches before staging, and cannot substitute a rewritten question',()=>{
  const original='**题：选择正确等式**\nA. 2+2=3\nB. 2+2=4';
  const tool=new api.LearningNotebookTools(async()=> '{}','a',[original]);
  assert.throws(()=>tool.applyReview(JSON.stringify({verdict:'wrong',feedback:'答错',mistakes:[selection(),selection({sourceIndex:99})]})),/编号无效/);
  assert.equal(tool.drafts.length,0);
  tool.applyReview(JSON.stringify({verdict:'wrong',feedback:'B正确',mistakes:[selection({question:'模型改写的题目',userAnswer:'A'})]}));
  assert.equal(tool.drafts[0].question,original);assert.equal(tool.drafts[0].userAnswer,'a');
});

test('wrong single-choice answers cannot be stored as the reference answer, and the model may correct its tool call',async()=>{
  const tool=new api.LearningNotebookTools(async()=> '{}','a',['题：选择动能\nA. 6J\nB. 9J']);
  const first=JSON.parse(await tool.execute('record_learning_mistake',JSON.stringify(selection({correctAnswer:'A'})),'m'));
  assert.equal(first.status,'empty');assert.equal(tool.drafts.length,0);
  assert.throws(()=>tool.applyReview(JSON.stringify({verdict:'wrong',feedback:'答错',mistakes:[selection({correctAnswer:'A (6J)'})]})),/正确答案不能/);
  await tool.execute('record_learning_mistake',JSON.stringify(selection({correctAnswer:'B，9J'})),'fixed');
  assert.equal(tool.drafts[0].answer,'B，9J');assert.equal(tool.drafts[0].userAnswer,'a');
  const schema=api.learningNotebookDefinitions()[1].function.parameters;
  assert.ok(schema.required.includes('correctAnswer'));assert.equal(schema.properties.answer,undefined);
});

test('display metadata omissions and legacy question fields do not lose a valid correctAnswer',async()=>{
  const original='题：选择正确等式\nA. 2+2=3\nB. 2+2=4';
  const tool=new api.LearningNotebookTools(async()=> '{}','a',[original]);
  await tool.execute('record_learning_mistake',JSON.stringify(selection({subject:'',title:''})),'m');
  assert.equal(tool.drafts[0].subject,'未指定科目');assert.equal(tool.drafts[0].title,original.slice(0,60));
  const legacy=new api.LearningNotebookTools(async()=> '{}','a',[original]);
  const old={...draft({question:original,userAnswer:'A',answer:undefined}),correctAnswer:'B，2+2=4'};
  await legacy.execute('record_learning_mistake',JSON.stringify(old),'old');
  assert.equal(legacy.drafts[0].answer,'B，2+2=4');assert.equal(legacy.drafts[0].userAnswer,'a');
});

test('saying cannot solve is retained as ungraded practice instead of being counted as an error',async()=>{
  const h=await harness();
  try{
    h.db.prepare('UPDATE messages SET text=? WHERE session_id=? AND id=2').run('我不会',h.session);
    const item=draft({userAnswer:'我不会',verdict:'unanswered'});
    const tool=new api.LearningNotebookTools(async()=> '{}','我不会',[question]);
    await assert.rejects(tool.execute('record_learning_mistake',JSON.stringify({...item,verdict:'wrong'}),'r'),/未作答不能/);
    await tool.execute('record_learning_mistake',JSON.stringify(item),'r');await h.save(tool.drafts);
    const row=h.db.prepare('SELECT wrong_count,last_wrong_at FROM wrong_questions').get();
    assert.equal(row.wrong_count,0);assert.equal(row.last_wrong_at,null);
    assert.equal(h.db.prepare('SELECT correct FROM wrong_attempts').get().correct,null);
    const stored=h.db.prepare('SELECT notes,analysis FROM wrong_questions').get();assert.match(stored.notes,/待巩固/);assert.match(stored.analysis,/正确结果：4/);assert.match(stored.analysis,/2与2相加/);
  }finally{h.db.close()}
});

test('saving a learning turn creates a missing subject folder and records answer, rationale and failed attempt atomically',async()=>{
  const h=await harness();try{
    await h.save();const folders=await h.repository.wrongQuestions().listFolders();
    assert.equal(folders.length,1);assert.equal(folders[0].name,'学习对话错题');assert.equal(folders[0].count,1);
    const q=(await h.repository.wrongQuestions().listQuestions(folders[0].id))[0];
    assert.equal(q.answer,'4');assert.match(q.notes,/加法/);assert.match(q.notes,/AI判为答错/);assert.match(q.analysis,/正确结果：4/);assert.match(q.analysis,/解法：[\s\S]*2与2相加/);
    assert.equal(q.review.wrongCount,1);assert.equal(q._if_answered,false);
    assert.equal(h.db.prepare('SELECT correct FROM wrong_attempts').get().correct,0);
    assert.equal(JSON.parse(h.db.prepare('SELECT content FROM wrong_initial_answers').get().content).text,'3');
    assert.equal((await h.repository.openSession(h.session)).messages.at(-1).text,'答案是4，少算了1。');
  }finally{h.db.close()}
});

test('all subjects reuse the single learning-chat folder and retain subject labels for filtered queries',async()=>{
  const h=await harness();try{
    const original=await h.repository.wrongQuestions().createFolder('学习对话错题');
    const q2='计算速度为2时间为3的路程？',q3='计算物质的量为2的粒子数？';
    h.db.prepare('UPDATE messages SET text=? WHERE session_id=? AND id=1').run([question,q2,q3].join('\n'),h.session);
    await h.save([draft(),draft({subject:'大学物理',question:q2}),draft({subject:'大学化学',question:q3})]);
    const folders=await h.repository.wrongQuestions().listFolders();assert.equal(folders.length,1);
    assert.equal(folders[0].id,original.id);assert.equal(folders[0].count,3);
    const filtered=JSON.parse(await h.repository.queryLearningNotebook(original.id,'大学物理'));
    assert.equal(filtered.data.questions.length,1);assert.equal(filtered.data.questions[0].question,q2);
    assert.equal(h.db.prepare('SELECT count(*) AS n FROM wrong_attempts').get().n,3);
  }finally{h.db.close()}
});

test('notebook write failure rolls back reply, learning progress, folder allocation and questions; retry succeeds once',async()=>{
  const h=await harness();try{
    const execute=h.port.execute;h.port.execute=async(s,a)=>{if(s.startsWith('INSERT INTO wrong_attempts'))throw Error('disk failure');return execute(s,a)};
    await assert.rejects(h.save(),/disk failure/);
    assert.equal((await h.repository.wrongQuestions().listFolders()).length,0);
    assert.equal(h.db.prepare('SELECT count(*) AS n FROM wrong_questions').get().n,0);
    assert.equal(h.db.prepare('SELECT status FROM messages WHERE session_id=? AND id=2').get(h.session).status,'pending');
    assert.equal((await h.repository.openSession(h.session)).messages.length,2);
    assert.equal(await h.repository.readTutoringState(h.session),h.state);
    h.port.execute=execute;await h.save();
    await assert.rejects(h.save(),/cancelled or removed/);
    assert.equal(h.db.prepare('SELECT count(*) AS n FROM wrong_questions').get().n,1);
    assert.equal(h.db.prepare('SELECT count(*) AS n FROM wrong_attempts').get().n,1);
  }finally{h.db.close()}
});

test('repeating an actual failed attempt reuses the question, preserves user edits and adds attempt history',async()=>{
  const h=await harness();try{
    await h.save();h.db.prepare('UPDATE wrong_questions SET notes=?').run('用户自己的笔记');
    await h.repository.appendUserMessage(h.session,{id:4,role:'user',text:'还是3'});
    await h.save([draft({userAnswer:'还是3',explanation:'新一轮讲解不应覆盖首次答案'})],4);
    assert.equal(h.db.prepare('SELECT count(*) AS n FROM wrong_questions').get().n,1);
    assert.equal(h.db.prepare('SELECT count(*) AS n FROM wrong_attempts').get().n,2);
    assert.equal(h.db.prepare('SELECT wrong_count FROM wrong_questions').get().wrong_count,2);
    assert.equal(h.db.prepare('SELECT notes FROM wrong_questions').get().notes,'用户自己的笔记');
    const fixed=h.db.prepare('SELECT analysis FROM wrong_questions').get().analysis;assert.match(fixed,/2与2相加/);assert.doesNotMatch(fixed,/新一轮讲解/);
  }finally{h.db.close()}
});

test('stale, cancelled and non-learning turns cannot write notebook records',async()=>{
  const h=await harness();try{
    await assert.rejects(h.repository.completeTurn(h.session,2,{id:3,role:'assistant',text:'伪造'},true,0,false,h.state,JSON.stringify([draft({userAnswer:'9'})])),/真实文字/);
    await assert.rejects(h.repository.completeTurn(h.session,2,{id:3,role:'assistant',text:'伪造'},true,0,false,undefined,JSON.stringify([draft()])),/Only a learning/);
    await h.repository.interruptTurn(h.session);await assert.rejects(h.save(),/cancelled or removed/);
    assert.equal((await h.repository.wrongQuestions().listFolders()).length,0);
  }finally{h.db.close()}
});

test('queries are bounded and return relevant text only, excluding image paths',async()=>{
  const h=await harness();try{
    const store=h.repository.wrongQuestions();const folder=await store.createFolder('大学物理');
    for(let i=0;i<10;i++)await store.createQuestion(folder.id,{title:'题'+i,content:{text:'a'.repeat(1200),images:['private-photo.jpg']},notes:'b'.repeat(900)});
    const names=JSON.parse(await h.repository.queryLearningNotebook(0,'大学物理'));assert.equal(names.data.folders.length,1);
    const response=await h.repository.queryLearningNotebook(folder.id,'');const data=JSON.parse(response).data;
    assert.equal(data.questions.length,8);assert.equal(data.truncated,true);assert.equal(data.questions[0].truncated,true);
    assert.equal(data.questions[0].hasImages,true);assert.doesNotMatch(response,/private-photo/);
    let reads=0;const tool=new api.LearningNotebookTools(async()=>{reads++;return response},'3',[question]);
    for(let i=0;i<4;i++)await tool.execute('query_learning_notebook',JSON.stringify({folderId:folder.id,subject:''}),'r');
    assert.equal(reads,3);await assert.rejects(tool.execute('query_learning_notebook','{"folderId":-1,"subject":""}','r'),/参数无效/);
  }finally{h.db.close()}
});

test('the real Agent path queries existing weaknesses and stages mistakes until the response transaction commits',async()=>{
  const h=await harness();try{
    const folder=await h.repository.wrongQuestions().createFolder('学习对话错题');
    await h.repository.wrongQuestions().createQuestion(folder.id,{title:'左右极限',content:{text:'比较函数的左右极限',images:[]},notes:'科目：高等数学\n知识点：左右极限'});
    let step=0;
    const service=new api.OpenAIChatService({send:async request=>{
      const body=JSON.parse(request.body);const names=body.tools.map(t=>t.function.name);
      assert.ok(names.includes('record_learning_mistake'));assert.ok(names.includes('query_learning_notebook'));
      if(step++===0)return toolResponse(call('query_learning_notebook',{folderId:0,subject:'高等数学'},'q'));
      if(step===2){assert.ok(body.messages.some(m=>m.role==='tool'&&m.tool_call_id==='q'));return toolResponse(call('query_learning_notebook',{folderId:folder.id,subject:'高等数学'},'details'))}
      if(step===3){assert.ok(body.messages.some(m=>m.role==='tool'&&m.tool_call_id==='details'&&m.content.includes('左右极限')));return toolResponse(call('record_learning_mistake',draft(),'m'))}
      if(step===4)return toolResponse(call('update_learning_progress',JSON.parse(h.state),'p'));
      return {statusCode:200,body:JSON.stringify({choices:[{finish_reason:'stop',message:{content:'这里应该是4，先补练加法。'}}]})};
    },cancel(){}},{getKey:()=> 'anonymous-test-key'});
    const conversation=new api.AIConversation(service,()=>h.repository,async()=>({runGraph}));
    conversation.restore([{role:'user',content:'请出一道计算题'},{role:'assistant',content:question}]);
    const result=await conversation.send(testConfig(),'3','',h.session,false,undefined,true,'exam');
    assert.equal(result.status,'success');assert.equal(JSON.parse(result.learningMistakesJson).length,1);
    assert.equal((await h.repository.wrongQuestions().listFolders())[0].count,1,'model tool cannot write before reply commit');
    await h.repository.completeTurn(h.session,2,{id:3,role:'assistant',text:result.text},true,0,false,result.tutoringStateJson,result.learningMistakesJson);
    assert.equal((await h.repository.wrongQuestions().listFolders())[0].count,2);
  }finally{h.db.close()}
});

test('cancelling after a mistake is staged drops all notebook candidates and leaves the real database unchanged',async()=>{
  const h=await harness();try{
    let step=0,finish;
    const service=new api.OpenAIChatService({send:async()=>{
      if(step++===0)return toolResponse(call('record_learning_mistake',draft(),'m'));
      if(step===2)return toolResponse(call('update_learning_progress',JSON.parse(h.state),'p'));
      return new Promise(resolve=>{finish=resolve});
    },cancel(){}},{getKey:()=> 'anonymous-test-key'});
    const conversation=new api.AIConversation(service,()=>h.repository,async()=>({runGraph}));
    conversation.restore([{role:'user',content:'请出题'},{role:'assistant',content:question}]);
    const pending=conversation.send(testConfig(),'3','',h.session,false,undefined,true,'deep');
    for(let i=0;i<100&&!finish;i++)await new Promise(resolve=>setImmediate(resolve));
    assert.equal(typeof finish,'function');conversation.reset();
    finish({statusCode:200,body:JSON.stringify({choices:[{finish_reason:'stop',message:{content:'迟到的讲解'}}]})});
    const result=await pending;assert.equal(result.status,'cancelled');assert.equal(result.learningMistakesJson,undefined);
    assert.equal((await h.repository.wrongQuestions().listFolders()).length,0);
    assert.equal(h.db.prepare('SELECT count(*) AS n FROM wrong_attempts').get().n,0);
  }finally{h.db.close()}
});

for(const recovered of [true,false])test('staged notebook candidates commit only with valid repaired progress: '+recovered,async()=>{
  const h=await harness();try{
    let requests=0;
    const service=new api.OpenAIChatService({send:async request=>{
      if(++requests===1)return toolResponse(call('record_learning_mistake',draft(),'m'));
      if(requests===3){
        const body=JSON.parse(request.body);assert.equal(body.tool_choice.function.name,'update_learning_progress');
        if(recovered)return toolResponse(call('update_learning_progress',JSON.parse(h.state),'p'));
      }
      return {statusCode:200,body:JSON.stringify({choices:[{finish_reason:'stop',message:{content:'相加应该得到4，先补练加法。'}}]})};
    },cancel(){}},{getKey:()=> 'anonymous-test-key'});
    const conversation=new api.AIConversation(service,()=>h.repository,async()=>({runGraph}));
    conversation.restore([{role:'user',content:'请出题'},{role:'assistant',content:question}]);
    const result=await conversation.send(testConfig(),'3','',h.session,false,undefined,true,'exam');
    assert.equal(result.status,'success');assert.equal(requests,3);assert.match(result.text,/相加应该得到4/);
    if(!recovered){assert.match(result.text,/本轮学习进度未更新/);assert.equal(result.learningMistakesJson,undefined);assert.doesNotMatch(result.text,/本轮1道.*已收录/)}
    await h.repository.completeTurn(h.session,2,{id:3,role:'assistant',text:result.text},true,0,false,result.tutoringStateJson,result.learningMistakesJson);
    assert.equal((await h.repository.wrongQuestions().listFolders()).length,recovered?1:0);
    assert.equal((await h.repository.openSession(h.session)).messages.at(-1).text,result.text);
    assert.equal(await h.repository.readTutoringState(h.session),h.state);
  }finally{h.db.close()}
});

for(const verdict of ['wrong','unanswered','correct','not_answering','uncertain','invalid','unsupported'])test('mandatory end-of-turn review handles a model that jumps straight to a new question: '+verdict,async()=>{
  const h=await harness();try{
    const input=verdict==='unanswered'?'我不会':verdict==='correct'?'4':verdict==='not_answering'?'再来一道':'3';
    h.db.prepare('UPDATE messages SET text=? WHERE session_id=? AND id=2').run(input,h.session);
    let requests=0;
    const service=new api.OpenAIChatService({send:async request=>{
      if(++requests===1)return toolResponse(call('update_learning_progress',JSON.parse(h.state),'p'));
      if(requests===2||verdict==='unsupported')return {statusCode:200,body:JSON.stringify({choices:[{finish_reason:'stop',message:{content:'下一题：计算5+5。'}}]})};
      const body=JSON.parse(request.body);assert.equal(body.tool_choice.function.name,'review_learning_answer');
      assert.deepEqual(body.tools.map(t=>t.function.name),['review_learning_answer']);
      const items=verdict==='wrong'?[draft()]:verdict==='unanswered'?[draft({userAnswer:input,verdict:'unanswered'})]:verdict==='invalid'?[draft({userAnswer:'9'})]:[];
      return toolResponse(call('review_learning_answer',{verdict:verdict==='invalid'?'wrong':verdict,mistakes:items,feedback:'根据题面和本轮作答核对。'},'v'));
    },cancel(){}},{getKey:()=> 'anonymous-test-key'});
    const conversation=new api.AIConversation(service,()=>h.repository,async()=>({runGraph}));
    conversation.restore([{role:'user',content:'请出计算题'},{role:'assistant',content:question}]);
    const result=await conversation.send(testConfig(),input,'',h.session,false,undefined,true,'exam');
    assert.equal(result.status,'success');assert.equal(requests,verdict==='invalid'?4:3);
    const recorded=['wrong','unanswered'].includes(verdict);
    if(recorded){
      assert.match(result.text,/上一题反馈/);assert.match(result.text,/参考解答：4/);
      assert.doesNotMatch(result.text,/计算5\+5/);assert.match(result.text,/已收录到“学习对话错题”/);
      assert.equal(JSON.parse(result.tutoringStateJson).phase,'reviewing');
    }else{
      assert.equal(result.learningMistakesJson,undefined);
      if(['uncertain','invalid','unsupported'].includes(verdict))assert.match(result.text,/尚未完成核对/);
      else assert.doesNotMatch(result.text,/尚未完成核对/);
    }
    await h.repository.completeTurn(h.session,2,{id:3,role:'assistant',text:result.text},true,0,false,result.tutoringStateJson,result.learningMistakesJson);
    const folders=await h.repository.wrongQuestions().listFolders();assert.equal(folders.length,recorded?1:0);
    if(recorded)assert.equal(h.db.prepare('SELECT wrong_count FROM wrong_questions').get().wrong_count,verdict==='wrong'?1:0);
  }finally{h.db.close()}
});

test('cancelling the mandatory notebook review cancels HTTP and prevents late notebook writes',async()=>{
  const h=await harness();try{
    let requests=0,finish,cancelled=0;
    const service=new api.OpenAIChatService({send:async()=>{
      if(++requests===1)return toolResponse(call('update_learning_progress',JSON.parse(h.state),'p'));
      if(requests===2)return {statusCode:200,body:JSON.stringify({choices:[{finish_reason:'stop',message:{content:'下一题'}}]})};
      return new Promise(resolve=>{finish=resolve});
    },cancel(){cancelled++}},{getKey:()=> 'anonymous-test-key'});
    const conversation=new api.AIConversation(service,()=>h.repository,async()=>({runGraph}));
    conversation.restore([{role:'user',content:'请出题'},{role:'assistant',content:question}]);
    const before=cancelled;const pending=conversation.send(testConfig(),'3','',h.session,false,undefined,true,'exam');
    for(let i=0;i<100&&!finish;i++)await new Promise(resolve=>setImmediate(resolve));
    assert.equal(typeof finish,'function');conversation.reset();assert.equal(cancelled,before+1);
    finish(toolResponse(call('review_learning_answer',{verdict:'wrong',mistakes:[draft()],feedback:'答错'},'v')));
    assert.equal((await pending).status,'cancelled');assert.equal((await h.repository.wrongQuestions().listFolders()).length,0);
  }finally{h.db.close()}
});
