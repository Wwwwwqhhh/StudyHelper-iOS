import assert from 'node:assert/strict';
import test from 'node:test';
import { readFile } from 'node:fs/promises';
import { stripTypeScriptTypes } from 'node:module';
import { DatabaseSync } from 'node:sqlite';
import { api as domain } from './course-agent-test-api.mjs';

// Run the shipped action modules, replacing only native UI/config boundaries.
const paths = ['mock/PrototypeData.ets', 'services/AIStudyContextService.ets', 'services/VoiceReply.ets',
  'services/StudyHistoryContext.ets', 'services/DemoChatService.ets', 'services/ChatAttachment.ets',
  'application/CourseActions.ets', 'application/TaskActions.ets',
  'application/AISettingsActions.ets', 'application/ChatActions.ets', 'application/ConversationActions.ets'];
const prefix = `import { api } from '${new URL('./course-agent-test-api.mjs', import.meta.url).href}';
const { courseScheduleFocus, courseScheduleDisplayDate, courseViewForDate, COURSE_TOOLS_ENABLE_HINT,
  needsCourseImportGuidance, courseImportTasks } = api;
const Edge = { Top: 'top' };
export const aiConfigService = {
  result: { status: 'unconfigured', message: '' }, profile: undefined,
  getResult() { return this.result; }, getActiveProfile() { return this.profile; }
};
const aiCredentialStore = { getKey() { return 'anonymous-test-key'; } };
`;
const source = (await Promise.all(paths.map(async path =>
  (await readFile(new URL('../entry/src/main/ets/' + path, import.meta.url), 'utf8'))
    .replace(/^import .*;\r?\n/gm, '')))).join('\n');
const { CourseActions, TaskActions, AISettingsActions, ChatActions, ConversationActions, aiConfigService, validateChatAttachment,
  chatAttachmentPreview, chatAttachmentName, chatAttachmentQuestion, chatAttachmentType } =
  await import('data:text/javascript;base64,' + Buffer.from(prefix + stripTypeScriptTypes(source, { mode: 'transform' })).toString('base64'));

function host(overrides = {}) {
  return {
    alive: true, initialized: true, dataBusy: false, savingReply: false,
    storageReady: true, storageError: '', chatReadOnly: false, thinking: false,
    sessionId: 'session-1', sessionMode: 'demo', turnGeneration: 1, messageId: 1,
    messages: [], tasks: [], sessions: [], taskStage: 0, pendingTask: false,
    draftPublished:'', draftStatus:'pending', draftScore:'', inputText: '', cloudConfigured: false, activeModelName: '', sheet: '',
    completionTaskId:'',completionStage:'',completionScore:'',
    courseActionId: '', courseActionSession: '', courseCommitId: 'commit-1', expectedImportId: '',
    courseImporting: true, courseImportError: '', courseStartDate: '', courseEntries: [],
    canWrite() { return this.storageReady && !this.dataBusy && !this.savingReply; },
    showNotice(text) { this.notice = text; },
    switchTab(tab) { this.selectedTab = tab; }, scrollChat() {},
    async refreshSessions() {}, applyConversation(value) { this.restored = value; },
    aiConversation: { reset() {}, restore(value) { this.context = value; } },
    ...overrides
  };
}

test('chat mode switching preserves drafts and restores independent regular and tutoring sessions in real SQLite', async () => {
  const db = new DatabaseSync(':memory:');
  const repository = new domain.StudyRepository({
    execute: async (sql, args) => { db.prepare(sql).run(...args); },
    query: async (sql, args) => db.prepare(sql).all(...args),
    begin: async () => { db.exec('BEGIN'); }, commit: async () => { db.exec('COMMIT'); }, rollback: async () => { db.exec('ROLLBACK'); }
  });
  try {
    await repository.initialize([]);
    const regular = await repository.createSession('cloud', 'existing-model', [{ id: 1, role: 'assistant', text: '普通聊天内容' }]);
    const h = host({ repository, cloudConfigured: true, activeModelName: 'existing-model', tutoring: false,
      sessionId: regular.session.id, sessionMode: 'cloud', sessionModelName: 'existing-model', messages: regular.messages, inputText: '我有导数基础，想学链式法则',
      welcomeMessages: () => [{ id: 1, role: 'assistant', text: '普通欢迎' }], updateChatStatus() {},
      async stopActiveTurn() { this.aiConversation.reset(); }
    });
    await ConversationActions.switchChatMode(h, true);
    assert.equal(h.tutoring, true); assert.equal(h.chatReadOnly, false);
    assert.notEqual(h.sessionId, regular.session.id); assert.match(h.messages[0].text, /想学习.*基础/s);
    assert.equal(h.inputText, '我有导数基础，想学链式法则');
    const lessonId = h.sessionId;
    const state = JSON.stringify({ ...JSON.parse(await repository.readTutoringState(lessonId)), topic: '链式法则', phase: 'ended', summary: '下一次继续复合函数。' });
    await repository.appendUserMessage(lessonId, { id: 2, role: 'user', text: '结束学习' });
    await repository.completeTurn(lessonId, 2, { id: 3, role: 'assistant', text: '下次从复合函数继续。' }, true, 0, false, state);
    await ConversationActions.switchChatMode(h, false);
    assert.equal(h.sessionId, regular.session.id); assert.equal(h.tutoring, false);
    assert.equal(h.messages[0].text, '普通聊天内容'); assert.equal(h.inputText, '我有导数基础，想学链式法则');
    await ConversationActions.switchChatMode(h, true);
    assert.equal(h.sessionId, lessonId); assert.equal(h.messages.at(-1).text, '下次从复合函数继续。');
    assert.equal(await repository.readTutoringState(lessonId), state);
    assert.equal((await repository.listSessions()).length, 2, 'repeated switches do not create empty sessions');
  } finally { db.close(); }
});

async function modeFixture() {
  const db = new DatabaseSync(':memory:');
  const port = {
    execute: async (sql, args) => { db.prepare(sql).run(...args); },
    query: async (sql, args) => db.prepare(sql).all(...args),
    begin: async () => { db.exec('BEGIN'); }, commit: async () => { db.exec('COMMIT'); }, rollback: async () => { db.exec('ROLLBACK'); }
  };
  const repository = new domain.StudyRepository(port);
  await repository.initialize([]);
  const regular = await repository.createSession('cloud', 'model-A', [{id:1,role:'assistant',text:'当前常规聊天'}]);
  const h = host({repository,cloudConfigured:true,activeModelName:'model-A',
    welcomeMessages:()=>[{id:1,role:'assistant',text:'新常规聊天'}],updateChatStatus(){},
    async stopActiveTurn(){this.aiConversation.reset();}});
  ConversationActions.applyConversation(h,regular);
  return {db,port,repository,h,regular};
}

test('manual new chat refreshes the current empty session and creates a new session after a user message', async () => {
  const {db,repository,h,regular}=await modeFixture();
  try {
    h.inputText='还没发送的草稿';
    const messages=h.messages;
    db.prepare('UPDATE sessions SET updated_at=? WHERE id=?').run(1,regular.session.id);
    await ConversationActions.newConversation(h);
    assert.equal(h.sessionId,regular.session.id);
    assert.equal(h.sessions.length,1);
    assert.ok(h.sessions[0].updatedAt>1);
    assert.equal(h.sessions[0].createdAt,regular.session.createdAt);
    assert.equal(h.messages,messages);
    assert.equal(h.inputText,'还没发送的草稿');

    await ConversationActions.switchChatMode(h,'exam');
    const exam=h.sessionId;
    await ConversationActions.newConversation(h);
    assert.equal(h.sessionId,exam);
    assert.equal(h.chatMode,'exam');
    assert.equal((await repository.listSessions()).length,2);

    await repository.appendUserMessage(exam,{id:2,role:'user',text:'已经发送的问题'});
    ConversationActions.applyConversation(h,await repository.openSession(exam));
    await ConversationActions.newConversation(h);
    assert.notEqual(h.sessionId,exam);
    assert.equal(h.chatMode,'regular');
    assert.equal(h.inputText,'');
    assert.equal((await repository.listSessions()).length,3);
    assert.equal((await repository.openSession(exam)).messages[1].text,'已经发送的问题');
  } finally {db.close();}
});

test('focused learning always creates an independent session without reopening old learning history',async()=>{
  const {db,repository,h,regular}=await modeFixture();
  try {
    await ConversationActions.switchChatMode(h,'deep');const old=h.sessionId;
    await repository.appendUserMessage(old,{id:2,role:'user',text:'旧题'});
    await repository.completeTurn(old,2,{id:3,role:'assistant',text:'旧解析'},true,0,false);
    const prompt='请围绕当前极限题进行专项学习';
    assert.equal(await ConversationActions.newFocusedLearning(h,prompt,'deep'),true);
    assert.notEqual(h.sessionId,old);assert.notEqual(h.sessionId,regular.session.id);
    assert.equal(h.chatMode,'deep');assert.equal(h.selectedTab,3);assert.equal(h.inputText,prompt);
    assert.equal(h.messages.length,1);assert.equal(await repository.readChatModePartner(h.sessionId,'deep'),'');
    assert.equal((await repository.openSession(old)).messages.at(-1).text,'旧解析');
    const first=h.sessionId;assert.equal(await ConversationActions.newFocusedLearning(h,prompt,'deep'),true);assert.notEqual(h.sessionId,first);
    h.thinking=true;const before=h.sessionId;
    assert.equal(await ConversationActions.newFocusedLearning(h,prompt,'deep'),false);assert.equal(h.sessionId,before);
    h.thinking=false;h.cloudConfigured=false;
    assert.equal(await ConversationActions.newFocusedLearning(h,prompt,'deep'),false);assert.equal(h.sessionId,before);
  } finally {db.close();}
});

test('a new regular conversation starts fresh tutoring and each round retains its own pair',async()=>{
  const {db,repository,h,regular}=await modeFixture();
  try {
    await ConversationActions.switchChatMode(h,true);const oldLesson=h.sessionId;
    await repository.appendUserMessage(oldLesson,{id:2,role:'user',text:'旧的导数课程'});
    await repository.completeTurn(oldLesson,2,{id:3,role:'assistant',text:'旧课程讲解'},true,0,false);
    await ConversationActions.newConversation(h);const freshRegular=h.sessionId;
    assert.equal(h.tutoring,false);assert.notEqual(freshRegular,regular.session.id);
    assert.equal(await repository.readChatModePartner(freshRegular),'');
    h.inputText='想学大学物理';await ConversationActions.switchChatMode(h,true);const freshLesson=h.sessionId;
    assert.notEqual(freshLesson,oldLesson);assert.equal(h.messages.length,1);
    assert.match(h.messages[0].text,/想学习/);assert.equal(h.inputText,'想学大学物理');
    await ConversationActions.switchChatMode(h,false);assert.equal(h.sessionId,freshRegular);
    await ConversationActions.switchChatMode(h,true);assert.equal(h.sessionId,freshLesson);
    assert.equal((await repository.listSessions()).length,4);
    await ConversationActions.openConversation(h,oldLesson);assert.equal(h.messages.at(-1).text,'旧课程讲解');
    await ConversationActions.switchChatMode(h,false);assert.equal(h.sessionId,regular.session.id);
    await ConversationActions.switchChatMode(h,true);assert.equal(h.sessionId,oldLesson);
  } finally {db.close()}
});

test('legacy unpaired history never becomes the automatic target of a mode switch',async()=>{
  const {db,repository,h,regular}=await modeFixture();
  try {
    const legacy=await repository.createSession('cloud','model-A',[{id:1,role:'assistant',text:'很久以前的辅导'}],true);
    await ConversationActions.switchChatMode(h,true);
    assert.notEqual(h.sessionId,legacy.session.id);assert.match(h.messages[0].text,/想学习/);
    await ConversationActions.openConversation(h,legacy.session.id);
    assert.equal(h.messages[0].text,'很久以前的辅导');
    await ConversationActions.switchChatMode(h,false);assert.notEqual(h.sessionId,regular.session.id);
    const legacyRegular=h.sessionId;await ConversationActions.switchChatMode(h,true);
    assert.equal(h.sessionId,legacy.session.id);
    assert.equal(await repository.readChatModePartner(legacyRegular),legacy.session.id);
  } finally {db.close()}
});

test('three chat modes restore their own messages and progress within one round',async()=>{
  const {db,repository,h,regular}=await modeFixture();
  try {
    h.inputText='复习极限';await ConversationActions.switchChatMode(h,'exam');const exam=h.sessionId;
    assert.equal(h.chatMode,'exam');assert.match(h.messages[0].text,/先出1—2道诊断题/);
    const examState=JSON.stringify({...JSON.parse(await repository.readTutoringState(exam)),topic:'极限诊断',reviewPoints:['左右极限']});
    await repository.appendUserMessage(exam,{id:2,role:'user',text:'不会判断左右极限'});
    await repository.completeTurn(exam,2,{id:3,role:'assistant',text:'从左右极限补练'},true,0,false,examState);
    await ConversationActions.switchChatMode(h,'deep');const deep=h.sessionId;
    assert.notEqual(deep,exam);assert.equal(h.chatMode,'deep');assert.match(h.messages[0].text,/详细讲清概念/);
    const deepState=JSON.stringify({...JSON.parse(await repository.readTutoringState(deep)),topic:'连续性原理'});
    await repository.appendUserMessage(deep,{id:2,role:'user',text:'详细解释连续性'});
    await repository.completeTurn(deep,2,{id:3,role:'assistant',text:'连续性的定义与条件'},true,0,false,deepState);
    for(const [mode,id,text] of [['regular',regular.session.id,'当前常规聊天'],['exam',exam,'从左右极限补练'],['deep',deep,'连续性的定义与条件'],['exam',exam,'从左右极限补练']]){
      await ConversationActions.switchChatMode(h,mode);assert.equal(h.chatMode,mode);assert.equal(h.sessionId,id);
      assert.equal(h.messages.at(-1).text,text);assert.equal(h.inputText,'复习极限');
    }
    assert.equal((await repository.listSessions()).length,3);
    assert.equal(await repository.readTutoringState(exam),examState);
    assert.equal(await repository.readTutoringState(deep),deepState);
    h.repository=new domain.StudyRepository({execute:async(s,a)=>db.prepare(s).run(...a),query:async(s,a)=>db.prepare(s).all(...a),begin:async()=>db.exec('BEGIN'),commit:async()=>db.exec('COMMIT'),rollback:async()=>db.exec('ROLLBACK')});
    await h.repository.initialize([]);await ConversationActions.switchChatMode(h,'deep');assert.equal(h.sessionId,deep);
  } finally {db.close()}
});

test('legacy tutoring becomes deep learning and its reciprocal pair migrates when exam mode is added',async()=>{
  const {db,repository,h,regular}=await modeFixture();
  try {
    const legacy=await repository.createSession('cloud','model-A',[{id:1,role:'assistant',text:'旧辅导进度'}],true);
    db.prepare("DELETE FROM app_state WHERE key LIKE 'chat-mode:%' OR key LIKE 'chat-mode-group:%'").run();
    db.prepare('INSERT INTO app_state VALUES (?,?)').run('chat-mode-partner:'+regular.session.id,legacy.session.id);
    db.prepare('INSERT INTO app_state VALUES (?,?)').run('chat-mode-partner:'+legacy.session.id,regular.session.id);
    assert.equal((await repository.openSession(legacy.session.id)).session.chatMode,'deep');
    await ConversationActions.switchChatMode(h,'deep');assert.equal(h.sessionId,legacy.session.id);
    assert.equal(h.messages[0].text,'旧辅导进度');const state=await repository.readTutoringState(h.sessionId);
    await ConversationActions.switchChatMode(h,'exam');const exam=h.sessionId;
    assert.notEqual(exam,legacy.session.id);
    await ConversationActions.switchChatMode(h,'regular');assert.equal(h.sessionId,regular.session.id);
    await ConversationActions.switchChatMode(h,'deep');assert.equal(h.sessionId,legacy.session.id);
    assert.equal(await repository.readTutoringState(h.sessionId),state);
    await ConversationActions.switchChatMode(h,'exam');assert.equal(h.sessionId,exam);
  } finally {db.close()}
});

test('new chat starts a separate three-mode round and deleting one mode preserves the other two',async()=>{
  const {db,repository,h,regular}=await modeFixture();
  try {
    await ConversationActions.switchChatMode(h,'exam');const oldExam=h.sessionId;
    await ConversationActions.switchChatMode(h,'deep');const oldDeep=h.sessionId;
    await repository.deleteSession(oldDeep);
    await ConversationActions.openConversation(h,oldExam);
    await ConversationActions.switchChatMode(h,'regular');assert.equal(h.sessionId,regular.session.id);
    await ConversationActions.switchChatMode(h,'deep');const replaced=h.sessionId;assert.notEqual(replaced,oldDeep);
    await ConversationActions.switchChatMode(h,'exam');assert.equal(h.sessionId,oldExam);
    await repository.appendUserMessage(oldExam,{id:2,role:'user',text:'复习计算机网络'});
    await ConversationActions.newConversation(h);const fresh=h.sessionId;
    assert.equal(h.chatMode,'regular');await ConversationActions.switchChatMode(h,'exam');assert.notEqual(h.sessionId,oldExam);
    await ConversationActions.switchChatMode(h,'deep');assert.notEqual(h.sessionId,replaced);
    await ConversationActions.switchChatMode(h,'regular');assert.equal(h.sessionId,fresh);
  } finally {db.close()}
});

test('unknown mode cannot change a session or write data',async()=>{
  const {db,repository,h,regular}=await modeFixture();
  try {
    await ConversationActions.switchChatMode(h,'unknown');assert.equal(h.sessionId,regular.session.id);
    assert.equal((await repository.listSessions()).length,1);
  } finally {db.close()}
});

test('mode pairing survives repository recreation and deleting a partner cannot reopen unrelated history',async()=>{
  const {db,port,repository,h,regular}=await modeFixture();
  try {
    await ConversationActions.switchChatMode(h,true);const lesson=h.sessionId;
    h.repository=new domain.StudyRepository(port);await h.repository.initialize([]);
    await ConversationActions.switchChatMode(h,false);assert.equal(h.sessionId,regular.session.id);
    await ConversationActions.switchChatMode(h,true);assert.equal(h.sessionId,lesson);
    await ConversationActions.switchChatMode(h,false);
    await repository.deleteSession(lesson);
    assert.equal(await repository.readChatModePartner(regular.session.id),'');
    assert.equal(await repository.readChatModePartner(lesson),'');
    const unrelated=await repository.createSession('cloud','model-A',[],true);
    await ConversationActions.switchChatMode(h,true);
    assert.notEqual(h.sessionId,lesson);assert.notEqual(h.sessionId,unrelated.session.id);
    await ConversationActions.switchChatMode(h,false);assert.equal(h.sessionId,regular.session.id);
  } finally {db.close()}
});

test('changing model creates a separate round without replacing the original pair',async()=>{
  const {db,repository,h,regular}=await modeFixture();
  try {
    await ConversationActions.switchChatMode(h,true);const oldLesson=h.sessionId;
    await ConversationActions.switchChatMode(h,false);
    h.activeModelName='model-B';h.chatReadOnly=true;
    await ConversationActions.switchChatMode(h,true);const newLesson=h.sessionId;
    assert.notEqual(newLesson,oldLesson);assert.equal(h.sessionModelName,'model-B');
    assert.equal(await repository.readChatModePartner(newLesson),'');
    assert.equal(await repository.readChatModePartner(regular.session.id),oldLesson);
    await ConversationActions.switchChatMode(h,false);const newRegular=h.sessionId;
    assert.notEqual(newRegular,regular.session.id);assert.equal(h.sessionModelName,'model-B');
    await ConversationActions.switchChatMode(h,true);assert.equal(h.sessionId,newLesson);
  } finally {db.close()}
});

test('paired-session write failure rolls back the new session, active pointer and pair metadata',async()=>{
  const {db,port,repository,h,regular}=await modeFixture();
  try {
    const execute=port.execute;let writes=0;
    port.execute=async(sql,args)=>{
      if(args[0]?.startsWith?.('chat-mode-group:') && ++writes===2)throw Error('pair write failed');
      await execute(sql,args);
    };
    h.inputText='保留我的草稿';await ConversationActions.switchChatMode(h,true);
    assert.equal(h.sessionId,regular.session.id);assert.equal(h.tutoring,false);
    assert.equal(h.inputText,'保留我的草稿');assert.match(h.notice,/模式切换失败/);assert.equal(h.dataBusy,false);
    assert.equal((await repository.listSessions()).length,1);
    assert.equal(await repository.getActiveSessionId(),regular.session.id);
    assert.equal(await repository.readChatModePartner(regular.session.id),'');
    assert.equal(db.prepare("SELECT count(*) AS n FROM app_state WHERE key LIKE 'chat-mode-group:%'").get().n,1);
  } finally {db.close()}
});

test('repository refuses missing, same-mode or different-model pairing sources',async()=>{
  const {db,repository,regular}=await modeFixture();
  try {
    await assert.rejects(repository.createSession('cloud','model-A',[],true,'missing'),/no longer exists/);
    await assert.rejects(repository.createSession('cloud','model-A',[],false,regular.session.id),/Incompatible/);
    await assert.rejects(repository.createSession('cloud','model-B',[],true,regular.session.id),/Incompatible/);
    assert.equal((await repository.listSessions()).length,1);
  } finally {db.close()}
});

test('failed or unavailable mode switches keep the current label, messages and draft unchanged', async () => {
  const messages = [{ id: 1, role: 'assistant', text: '原对话' }];
  const h = host({ cloudConfigured: true, activeModelName: 'model', tutoring: false, messages, inputText: '原草稿',
    repository: { async listSessions() { throw Error('disk'); } }, async stopActiveTurn() {} });
  await ConversationActions.switchChatMode(h, true);
  assert.equal(h.tutoring, false); assert.equal(h.messages, messages); assert.equal(h.inputText, '原草稿');
  assert.equal(h.dataBusy, false); assert.match(h.notice, /模式切换失败/);
  h.cloudConfigured = false;
  await ConversationActions.switchChatMode(h, true);
  assert.equal(h.tutoring, false); assert.match(h.notice, /先.*配置/);
});

test('model-selected homework handoff keeps the original user message and does not fabricate an assistant result',async()=>{
 aiConfigService.result={status:'configured',config:{}};aiConfigService.profile={protocol:'openai-chat-completions',credentialId:'test'};
 const calls=[];const h=host({repository:{async appendUserMessage(session,message){calls.push(['append',message.id]);}},
  aiConversation:{async send(){return {status:'tools',toolCalls:[{id:'c',function:{name:'open_homework_sync',arguments:'{}'}}]};}},
  async beginHomeworkFromAgent(session,id,generation,text){calls.push(['handoff',session,id,generation,text]);}});
 try {
  await ChatActions.sendMessage(h,'更新编译原理的任务');await new Promise(resolve=>setImmediate(resolve));
  assert.equal(calls.filter(c=>c[0]==='append').length,1);assert.deepEqual(calls[1],['handoff','session-1',2,2,'更新编译原理的任务']);
 } finally {aiConfigService.result={status:'unconfigured',message:''};aiConfigService.profile=undefined;}
});

test('an accepted voice turn does not navigate away from the page opened while saving',async()=>{
 aiConfigService.result={status:'configured',config:{}};aiConfigService.profile={protocol:'openai-chat-completions',credentialId:'test'};
 let release;const held=new Promise(resolve=>release=resolve);const accepted=[];const handoffs=[];
 const h=host({selectedTab:3,repository:{async appendUserMessage(){await held;}},
  aiConversation:{async send(){return {status:'tools',toolCalls:[{id:'tool',function:{name:'open_homework_sync',arguments:'{}'}}]};}},
  async beginHomeworkFromAgent(_session,_id,_generation,_text,voiceOrigin){handoffs.push(voiceOrigin);}});
 try {
  const run=ChatActions.sendMessage(h,'同步任务',undefined,undefined,id=>accepted.push(id));
  await new Promise(resolve=>setImmediate(resolve));h.selectedTab=1;h.sheet='settings';release();await run;await new Promise(resolve=>setImmediate(resolve));
  assert.deepEqual(accepted,[2]);assert.deepEqual(handoffs,[true]);assert.equal(h.selectedTab,1);assert.equal(h.sheet,'settings');
 }finally{aiConfigService.result={status:'unconfigured',message:''};aiConfigService.profile=undefined;}
});

test('a selected text file reaches the model after its turn is saved and is listed by name in the bubble',async()=>{
 const attachment=validateChatAttachment('notes.md','同步学习通作业\n复习线性代数');
 assert.throws(()=>validateChatAttachment('notes.pdf','text'),/文本文件/);
 assert.throws(()=>validateChatAttachment('large.txt','字'.repeat(1501)),/1500/);
 const calls=[];
 const h=host({
  repository:{async appendUserMessage(_session,message){calls.push(['save',message.text]);}},
  aiConversation:{async send(_config,text,_context,_session,attachmentTurn){calls.push(['model',text,attachmentTurn]);return {status:'cancelled'};}}
 });
 aiConfigService.result={status:'configured',config:{}};aiConfigService.profile={protocol:'openai-chat-completions',credentialId:'test'};
 try {
  await ChatActions.sendMessage(h,'提炼重点',attachment,()=>calls.push(['accepted']));
  assert.equal(calls[0][0],'save');assert.deepEqual(calls[1],['accepted']);
  assert.deepEqual(calls[2],['model',calls[0][1],true]);
  assert.match(calls[2][1],/复习线性代数/);
  assert.equal(chatAttachmentPreview(calls[0][1]),'【附件】notes.md\n提炼重点');
  assert.equal(chatAttachmentName(calls[0][1]),'notes.md');
  assert.equal(chatAttachmentQuestion(calls[0][1]),'提炼重点');
  assert.equal(chatAttachmentName('普通消息'),'');
 } finally {aiConfigService.result={status:'unconfigured',message:''};aiConfigService.profile=undefined;}
});

test('a text-only model refuses a picked image before writing the turn or accepting the draft', async()=>{
 const image=validateChatAttachment('题目.PNG','','AQID');
 assert.equal(chatAttachmentType(image.name),'图片');
 const notices=[];
 const h=host({
  showNotice:message=>notices.push(message),
  repository:{async appendUserMessage(){assert.fail('rejected turn must not be written');}},
  aiConversation:{async send(){assert.fail('rejected turn must not send a request');}}
 });
 aiConfigService.result={status:'configured',config:{}};
 aiConfigService.profile={protocol:'openai-chat-completions',credentialId:'test',model:'deepseek-chat'};
 try {
  await ChatActions.sendMessage(h,'看图',image,()=>assert.fail('rejected draft must be retained'));
  assert.match(notices[0],/不支持图片输入/);
  assert.equal(h.thinking,false);
 } finally {aiConfigService.result={status:'unconfigured',message:''};aiConfigService.profile=undefined;}
});

test('imported homework has no completion or edit path, only a delete confirmation',async()=>{
 const item={id:'cx:1',title:'同步作业',course:'课程',deadline:'保留',source:'remote',status:'pending',done:false};
 const h=host({tasks:[item],repository:{async confirmManualTaskDone(){assert.fail('imported completion must not execute')}}});
 await TaskActions.toggleTask(h,item.id);assert.equal(h.completionStage,'');assert.equal(h.tasks[0].status,'pending');
 TaskActions.openEditTask(h,item);assert.equal(h.deletionKind,'task');assert.equal(h.deletionId,item.id);assert.notEqual(h.sheet,'task');
});

test('manual pending and review items open grading directly; skipping keeps review and entering score completes',async()=>{
 const task={id:'manual',title:'手工作业',course:'课程',deadline:'明天',status:'pending',done:false};let confirms=0,grades=0;
 const h=host({tasks:[task],repository:{async confirmManualTaskDone(){confirms++},async gradeManualTask(id,score){grades++;assert.equal(score,0)}}});
 await TaskActions.toggleTask(h,task.id);assert.equal(confirms,1);assert.equal(h.completionStage,'score');assert.equal(h.tasks[0].status,'awaiting_review');
 h.completionScore='';await TaskActions.gradeTask(h);assert.equal(grades,0);assert.equal(h.completionStage,'score');
 TaskActions.closeCompletion(h);assert.equal(h.tasks[0].status,'awaiting_review');
 await TaskActions.toggleTask(h,task.id);assert.equal(h.completionStage,'score');assert.equal(confirms,1);
 h.completionScore='0';await TaskActions.gradeTask(h);
 assert.equal(grades,1);assert.equal(h.tasks[0].status,'completed');assert.equal(h.tasks[0].score,0);assert.equal(h.completionStage,'');
});

test('editing an already graded task refuses empty score before any write',async()=>{
 const h=host({tasks:[{id:'graded',source:'',score:0,status:'completed',done:true}],editingTaskId:'graded',draftTitle:'题目',draftStatus:'completed',draftScore:'   ',
 repository:{async updateTask(){assert.fail('must not erase score')}}});
 await TaskActions.addManualTask(h);assert.match(h.notice,/不能为空/);assert.equal(h.editingTaskId,'graded');
});

test('clearing all tasks applies only after a successful bulk write and preserves the list on failure',async()=>{
 const items=[{id:'one',title:'A'},{id:'two',source:'remote',title:'B'}];
 const h=host({tasks:items,repository:{async deleteAllTasks(){throw Error('disk')}}});
 await TaskActions.clearAllTasks(h);assert.equal(h.tasks,items);assert.match(h.notice,/清空失败/);
 h.repository.deleteAllTasks=async()=>{};await TaskActions.clearAllTasks(h);
 assert.deepEqual(h.tasks,[]);assert.equal(h.completionStage,'');assert.equal(h.dataBusy,false);
});

function confirmSave(h, date) {
  const draft = { system:'ai_generic',origin:'https://fixture.invalid',academicTerm:'',entries:[],errors:[],warnings:[],duplicateCount:0 };
  domain.courseImportTasks.start(h.courseCommitId, h.courseActionId, h.courseActionSession);
  const bound = domain.courseImportTasks.bind(h.courseCommitId, 'snapshot', 'config');
  const preview = domain.courseImportTasks.preview(bound, draft);
  domain.courseImportTasks.confirm(preview, 'config', draft, date);
  return draft;
}

test('course save preserves prepare, replace and acknowledge order and updates the original host', async () => {
  const calls = [];
  const schedule = { importId: 'new', startDate: '2026-09-01', academicTerm: '秋季', entries: [] };
  const h = host({ repository: {
    async prepareCourseImportCommit(id) { calls.push(['prepare', id]); },
    async replaceSchedule(draft, date, commit) { calls.push(['replace', date, commit]); return schedule; },
    async acknowledgeCourseImportCommit(id) { calls.push(['ack', id]); }
  } });
  await CourseActions.saveCourseImport(h, confirmSave(h, schedule.startDate), schedule.startDate);
  assert.deepEqual(calls.map(c => c[0]), ['prepare', 'replace', 'ack']);
  assert.equal(calls[1][2].expectedImportId, '');
  assert.equal(h.currentImportId, 'new');
  assert.equal(h.courseStartDate, schedule.startDate);
  assert.equal(h.courseImporting, false);
  assert.equal(h.selectedTab, 1);
  assert.equal(h.dataBusy, false);
});

test('ambiguous course save uses the receipt without a second write', async () => {
  let writes = 0;
  const h = host({ repository: {
    async prepareCourseImportCommit() {},
    async replaceSchedule() { writes++; throw Error('refresh interrupted'); },
    async readCourseImportReceipt() { return 'saved-import'; },
    async readSchedule() { return { importId: 'saved-import', entries: [], startDate: '2026-09-01', academicTerm: '' }; }
  } });
  await CourseActions.saveCourseImport(h, confirmSave(h, '2026-09-01'), '2026-09-01');
  assert.equal(writes, 1);
  assert.equal(h.currentImportId, 'saved-import');
  assert.equal(h.courseImportError, '');
  assert.equal(h.courseImporting, false);
});

test('failed course save keeps old schedule and the preview available', async () => {
  const original = [{ title: '原课表' }];
  const h = host({ courseEntries: original, repository: {
    async prepareCourseImportCommit() {}, async replaceSchedule() { throw Error('disk'); },
    async readCourseImportReceipt() { return ''; }
  } });
  await CourseActions.saveCourseImport(h, confirmSave(h, '2026-09-01'), '2026-09-01');
  assert.equal(h.courseEntries, original);
  assert.equal(h.courseImporting, true);
  assert.match(h.courseImportError, /旧课表保留/);
  assert.equal(h.dataBusy, false);
});
test('unconfirmed save cannot reach the repository',async()=>{
  const h=host({courseCommitId:'unconfirmed',repository:{
    async prepareCourseImportCommit(){assert.fail('no confirmation');},async readCourseImportReceipt(){return '';}
  }});
  await CourseActions.saveCourseImport(h,{},'2026-09-01');assert.match(h.courseImportError,/旧课表保留/);
});
test('double tap saves once and a post-save failure still uses the receipt',async()=>{
  let release,writes=0;const held=new Promise(resolve=>{release=resolve});
  const h=host({repository:{async prepareCourseImportCommit(){},async replaceSchedule(){writes++;await held;return {importId:'receipt',entries:[],startDate:'2026-09-01',academicTerm:''};},
    async acknowledgeCourseImportCommit(){throw Error('ack failed');},async readCourseImportReceipt(){return 'receipt';},
    async readSchedule(){return {importId:'receipt',entries:[],startDate:'2026-09-01',academicTerm:''};}
  }});
  const draft=confirmSave(h,'2026-09-01');const first=CourseActions.saveCourseImport(h,draft,'2026-09-01');
  await new Promise(resolve=>setImmediate(resolve));await CourseActions.saveCourseImport(h,draft,'2026-09-01');release();await first;
  assert.equal(writes,1);assert.equal(h.currentImportId,'receipt');assert.equal(h.courseImporting,false);assert.equal(domain.courseImportTasks.status(),'saved');
});

test('failed task write retains task values and edit draft', async () => {
  const tasks = [{ id: 't', title: '原作业', done: false }];
  const h = host({ tasks, editingTaskId: 't', draftTitle: '修改草稿', draftCourse: '', draftDeadline: '',
    repository: { async updateTask() { throw Error('disk'); } } });
  await TaskActions.toggleTask(h, 't');
  assert.equal(h.tasks, tasks);
  await TaskActions.addManualTask(h);
  assert.equal(h.draftTitle, '修改草稿');
  assert.equal(h.editingTaskId, 't');
  assert.equal(h.dataBusy, false);
});

test('late reply from a cancelled generation never writes into another session', async () => {
  let writes = 0;
  const h = host({ turnGeneration: 3, repository: { async completeTurn() { writes++; } } });
  await ChatActions.saveReply(h, { generation: 2, sessionId: 'old' });
  assert.equal(writes, 0);
  assert.equal(h.savingReply, false);
});

test('retrying a failed answer only persists the same reply and never invokes the model', async () => {
  let writes = 0;
  const value = { generation: 1, sessionId: 'session-1', userId: 2, reply: { id: 3, text: '公式回答' }, success: true, stage: 0, pending: false,
    tutoringStateJson: '{"topic":"公式"}', learningMistakesJson: '[{"question":"同一道题"}]' };
  const h = host({ thinking: true, repository: {
    async completeTurn(...args) {
      assert.equal(args[6],value.tutoringStateJson);assert.equal(args[7],value.learningMistakesJson);
      if (++writes === 1) throw Error('disk');
    },
    async openSession() { return { session: {}, messages: [value.reply] }; }
  }, aiConversation: { send() { assert.fail('must not send'); } } });
  await ChatActions.saveReply(h, value);
  assert.equal(h.pendingReply, value);
  assert.equal(h.storageReady, false);
  await ChatActions.saveReply(h, h.pendingReply);
  assert.equal(writes, 2);
  assert.equal(h.pendingReply, undefined);
  assert.equal(h.storageReady, true);
  assert.equal(h.thinking, false);
});

test('user-message persistence failure prevents all model requests and keeps input', async () => {
  const h = host({ inputText: '我的问题', repository: { async appendUserMessage() { throw Error('disk'); } },
    aiConversation: { send() { assert.fail('must not send'); } } });
  await ChatActions.sendMessage(h, h.inputText);
  assert.equal(h.inputText, '我的问题');
  assert.deepEqual(h.messages, []);
  assert.equal(h.dataBusy, false);
  assert.equal(h.thinking, false);
});

test('restoring history retains raw formulas and marks a different model read-only', () => {
  const messages = [{ id: 1, role: 'assistant', text: '\\[x^2\\]', status: 'complete' }];
  const h = host({ cloudConfigured: true, activeModelName: 'new-model', updateChatStatus() {} });
  ConversationActions.applyConversation(h, { session: { id: 'old', mode: 'cloud', model: 'old-model', messageCount: 1, taskStage: 0, pendingTask: false }, messages });
  assert.equal(h.messages, messages);
  assert.equal(h.messages[0].text, '\\[x^2\\]');
  assert.equal(h.chatReadOnly, true);
});

test('shared database queue serializes course, conversation and task operations and recovers after rollback', async () => {
  const { DatabaseSync } = await import('node:sqlite');
  const db = new DatabaseSync(':memory:');
  const events = [];
  let failCourse = false;
  const port = {
    async query(sql, args) { return db.prepare(sql).all(...args); },
    async execute(sql, args) {
      if (failCourse && sql === 'DELETE FROM current_schedule') throw Error('injected');
      db.prepare(sql).run(...args);
    },
    async begin() { events.push('begin'); await new Promise(r => setTimeout(r, 1)); db.exec('BEGIN'); },
    async commit() { db.exec('COMMIT'); events.push('commit'); },
    async rollback() { db.exec('ROLLBACK'); events.push('rollback'); }
  };
  try {
    const repository = new domain.StudyRepository(port);
    await repository.initialize([]);
    events.length = 0;
    failCourse = true;
    const results = await Promise.allSettled([
      repository.clearSchedule(), repository.createSession('demo', '', []),
      repository.addTask({ id: 'task', title: '队列测试', course: '', deadline: '', done: false }),
      repository.readCourseTimetable()
    ]);
    assert.deepEqual(results.map(r => r.status), ['rejected', 'fulfilled', 'fulfilled', 'fulfilled']);
    assert.deepEqual(events, ['begin', 'rollback', 'begin', 'commit']);
    assert.equal((await repository.listSessions()).length, 1);
    assert.equal((await repository.listTasks()).length, 1);
  } finally { db.close(); }
});

// Execute the shipped Index handoff/persistence methods without ArkUI rendering.
const indexSource=await readFile(new URL('../entry/src/main/ets/pages/Index.ets',import.meta.url),'utf8');
const startupMethods=indexSource.slice(indexSource.indexOf('  private async initializeLocalData():'),indexSource.indexOf('  applyConversation(conversation:'));
const {StartupHost}=await import('data:text/javascript;base64,'+Buffer.from(stripTypeScriptTypes(
  'const generateWrongQuestionAnswer=async()=>"测试完整解答"; const createDemoTasks=()=>[]; const getAIStorageContext=c=>c; const seedWrongQuestionExamples=async()=>{};\n'+
  'const console={info(){},error(){}}; export class StartupHost { startupSessionId="";\n'+startupMethods+'\n}',
  {mode:'transform'})).toString('base64'));
function startupHost(repository,overrides={}) {
  return Object.assign(new StartupHost(),host({repository,sessionId:'',cloudConfigured:true,activeModelName:'model-A',
    getUIContext:()=>({getHostContext:()=>({})}),
    welcomeMessages:()=>[{id:1,role:'assistant',text:'新聊天欢迎'}],updateChatStatus(){},applySchedule(){},
    initializeHomeworkReminders(){},
    applyConversation(value){ConversationActions.applyConversation(this,value)},
    async refreshSessions(){this.sessions=await repository.listSessions()},async stopActiveTurn(){},...overrides}));
}
test('startup creates a fresh regular session after used tutoring while history stays intact',async()=>{
  const {db,repository,h,regular}=await modeFixture();
  try {
    await repository.appendUserMessage(regular.session.id,{id:2,role:'user',text:'原常规提问'});
    await ConversationActions.switchChatMode(h,true);const oldLesson=h.sessionId;
    await repository.appendUserMessage(oldLesson,{id:2,role:'user',text:'原辅导提问'});
    const first=startupHost(repository);await first.initializeLocalData();
    assert.equal(first.storageReady,true);assert.equal(first.tutoring,false);
    assert.notEqual(first.sessionId,regular.session.id);assert.notEqual(first.sessionId,oldLesson);
    assert.equal(first.messages[0].text,'新聊天欢迎');assert.equal(await repository.readChatModePartner(first.sessionId),'');
    const second=startupHost(repository);await second.initializeLocalData();
    assert.equal(second.sessionId,first.sessionId);assert.equal(second.tutoring,false);
    assert.equal((await repository.openSession(regular.session.id)).messages[0].text,'当前常规聊天');
    assert.match((await repository.openSession(oldLesson)).messages[0].text,/想学习/);
    await ConversationActions.switchChatMode(second,true);assert.notEqual(second.sessionId,oldLesson);
  } finally {db.close()}
});

for(const mode of ['deep','exam']) {
 test(`restarting untouched ${mode} chat preserves its session, mode and linked regular chat`,async()=>{
  const {db,repository,h,regular}=await modeFixture();
  try {
   await ConversationActions.switchChatMode(h,mode);const emptyId=h.sessionId;
   const count=(await repository.listSessions()).length;
   for(let i=0;i<3;i++){
    const app=startupHost(repository);await app.initializeLocalData();
    assert.equal(app.storageReady,true);assert.equal(app.sessionId,emptyId);
    assert.equal(app.chatMode,mode);assert.equal(app.tutoring,true);assert.equal(app.chatReadOnly,false);
    assert.equal((await repository.listSessions()).length,count);
    assert.equal(await repository.readChatModePartner(emptyId,'regular'),regular.session.id);
   }
  } finally {db.close();}
 });
}

test('opening used history before restart does not abandon an existing untouched chat',async()=>{
 const {db,repository,regular}=await modeFixture();
 try {
  await repository.appendUserMessage(regular.session.id,{id:2,role:'user',text:'已经进行过的对话'});
  const empty=await repository.createSession('cloud','model-A',[{id:1,role:'assistant',text:'欢迎'}]);
  const count=(await repository.listSessions()).length;
  for(let i=0;i<3;i++){
   await repository.openSession(regular.session.id);
   const app=startupHost(repository);await app.initializeLocalData();
   assert.equal(app.storageReady,true);assert.equal(app.sessionId,empty.session.id);
   assert.equal(await repository.getActiveSessionId(),empty.session.id);
   assert.equal((await repository.listSessions()).length,count);
  }
  assert.equal((await repository.openSession(regular.session.id)).messages[1].text,'已经进行过的对话');
 } finally {db.close();}
});

test('repeated restarts reuse a welcome-only conversation but create a new one after any user turn',async()=>{
  const {db,repository,regular}=await modeFixture();
  try {
    const initialCount=(await repository.listSessions()).length;
    for(let i=0;i<3;i++){
      const app=startupHost(repository);await app.initializeLocalData();
      assert.equal(app.sessionId,regular.session.id);
      assert.equal((await repository.listSessions()).length,initialCount);
    }
    await repository.appendUserMessage(regular.session.id,{id:2,role:'user',text:'第一次提问'});
    const app=startupHost(repository);await app.initializeLocalData();
    assert.notEqual(app.sessionId,regular.session.id);
    assert.equal((await repository.listSessions()).length,initialCount+1);
    assert.equal((await repository.openSession(regular.session.id)).messages[1].text,'第一次提问');
  } finally {db.close()}
});

test('startup checks all saved user messages and does not reuse an empty session from another model',async()=>{
  const {db,repository,regular}=await modeFixture();
  try {
    await repository.appendUserMessage(regular.session.id,{id:2,role:'user',text:'早期提问'});
    for(let id=3;id<60;id++)db.prepare('INSERT INTO messages VALUES(?,?,?,?,?,?)').run(regular.session.id,id,'assistant','后续内容',Date.now(),'complete');
    const app=startupHost(repository);await app.initializeLocalData();assert.notEqual(app.sessionId,regular.session.id);
    const changed=startupHost(repository,{activeModelName:'model-B'});await changed.initializeLocalData();
    assert.notEqual(changed.sessionId,app.sessionId);assert.equal(changed.sessionModelName,'model-B');assert.equal(changed.chatReadOnly,false);
  } finally {db.close()}
});
test('startup in demo mode also creates a new regular conversation',async()=>{
  const {db,repository,regular}=await modeFixture();
  try {
    const h=startupHost(repository,{cloudConfigured:false,activeModelName:''});await h.initializeLocalData();
    assert.equal(h.storageReady,true);assert.equal(h.sessionMode,'demo');assert.equal(h.tutoring,false);
    assert.notEqual(h.sessionId,regular.session.id);
    const again=startupHost(repository,{cloudConfigured:false,activeModelName:''});await again.initializeLocalData();
    assert.equal(again.sessionId,h.sessionId);
  } finally {db.close()}
});
test('storage retry reuses the newly created session even if initialization failed after creation',async()=>{
  const {db,repository}=await modeFixture();
  try {
    const h=startupHost(repository);const apply=h.applySchedule;
    h.applySchedule=()=>{throw Error('refresh failed')};await h.initializeLocalData();
    assert.equal(h.storageReady,false);const created=h.startupSessionId;
    const count=(await repository.listSessions()).length;
    h.applySchedule=apply;await h.initializeLocalData();
    assert.equal(h.storageReady,true);assert.equal(h.sessionId,created);
    assert.equal((await repository.listSessions()).length,count);
    await ConversationActions.switchChatMode(h,true);const lesson=h.sessionId;
    await h.initializeLocalData();assert.equal(h.sessionId,lesson);assert.equal(h.tutoring,true);
  } finally {db.close()}
});
const indexMethods=indexSource.slice(indexSource.indexOf('  sendMessage(text:'),indexSource.indexOf('  finishReply(sessionId:'));
const {HomeworkChatHost,indexToolProfile}=await import('data:text/javascript;base64,'+Buffer.from(stripTypeScriptTypes(
  "import {api} from '" + new URL('./course-agent-test-api.mjs', import.meta.url).href + "';\n" +
  "const {isAIToolAllowed}=api; export const indexToolProfile={supportsToolCalling:true};\n" +
  "const aiConfigService={getActiveProfile:()=>indexToolProfile};\n" +
  'export class HomeworkChatHost {\n'+indexMethods+'\n}',{mode:'transform'})).toString('base64'));
function homeworkHost() {
 const writes=[];
 const h=Object.assign(new HomeworkChatHost(),host({thinking:false}),{
  homeworkRequestId:'',homeworkUserId:0,homeworkSyncRequested:false,homeworkReplySaved:false,
  homeworkFinishQueue:Promise.resolve(),
  repository:{
   async readSchedule(){return {importId:'real-term'};},
   async appendUserMessage(session,message){writes.push(['user',session,message.text]);},
   async openSession(session){return {session:{id:session},messages:[]};},
   async completeTurn(session,id,reply){writes.push(['reply',session,id,reply.text]);},
   async updateHomeworkReply(session,id,text){writes.push(['update',session,id,text]);},
   async listTasks(){return [{id:'saved'}];}
  }
 });
 return {h,writes};
}
test('homework sync enters chat once and persists login continuation into the same reply',async()=>{
 const {h,writes}=homeworkHost();h.switchTab(3);
 await h.beginHomeworkSync('同步本学期学习通作业');
 assert.equal(h.sheet,'');assert.equal(h.selectedTab,3);assert.equal(h.thinking,true);assert.equal(h.homeworkSyncRequested,true);
 assert.deepEqual(writes[0],['user','session-1','同步本学期学习通作业']);
 const request=h.homeworkRequestId;
 await h.receiveHomeworkResult(request,'请登录',true);
 assert.equal(h.homeworkSyncRequested,true);assert.equal(h.thinking,true);
 await h.receiveHomeworkResult(request,'已同步',false);
 assert.equal(h.homeworkSyncRequested,false);assert.equal(h.thinking,false);
 assert.equal(writes.filter(x=>x[0]==='reply').length,1);
 assert.deepEqual(writes.at(-1),['update','session-1',2,'已同步']);assert.equal(h.tasks[0].id,'saved');
});
test('voice homework handoff keeps an already-open settings page and selected tab',async()=>{
 const first=homeworkHost().h;first.selectedTab=1;first.sheet='settings';
 const accepted=[];await first.beginHomeworkSync('同步作业',id=>accepted.push(id));
 assert.deepEqual(accepted,[2]);assert.equal(first.sheet,'settings');assert.equal(first.selectedTab,1);assert.equal(first.homeworkSyncRequested,true);
 const second=homeworkHost().h;second.selectedTab=2;second.sheet='settings';
 await second.beginHomeworkFromAgent('session-1',2,1,'同步作业',true);
 assert.equal(second.sheet,'settings');assert.equal(second.selectedTab,2);assert.equal(second.homeworkSyncRequested,true);
});

test('widget cancellation ignores a late login callback and stays on schedule',async()=>{
 const {h,writes}=homeworkHost();
 await h.beginHomeworkSync('同步作业');const id=h.homeworkRequestId;
 h.selectedTab=1;
 await Promise.all([h.closeHomework(true),h.receiveHomeworkResult(id,'过期登录',true)]);
 assert.equal(h.selectedTab,1);assert.equal(h.thinking,false);assert.equal(h.homeworkSyncRequested,false);
 const replies=writes.filter(x=>x[0]==='reply'||x[0]==='update');
 assert.equal(replies.length,1);assert.match(replies[0][3],/取消/);
});
test('widget cancellation releases its request even if writing the final reply fails',async()=>{
 const {h,writes}=homeworkHost();
 await h.beginHomeworkSync('同步作业');const id=h.homeworkRequestId;
 h.repository.completeTurn=async()=>{throw Error('disk full')};
 await assert.rejects(h.closeHomework(true),/disk full/);
 assert.equal(h.homeworkRequestId,'');assert.equal(h.thinking,false);assert.equal(h.homeworkSyncRequested,false);
 await h.receiveHomeworkResult(id,'迟到的同步结果',false);
 assert.equal(writes.length,1);
});
test('ordinary sync close keeps its existing retry state on write failure',async()=>{
 const {h}=homeworkHost();
 await h.beginHomeworkSync('同步作业');const id=h.homeworkRequestId;
 h.repository.completeTurn=async()=>{throw Error('disk full')};
 await assert.rejects(h.closeHomework(),/disk full/);
 assert.equal(h.homeworkRequestId,id);assert.equal(h.selectedTab,3);
});
test('closing settings does not fabricate a sync reply; cancelling chat sync saves cancellation once',async()=>{
 const {h,writes}=homeworkHost();
 await h.closeHomework();assert.equal(h.sheet,'settings');assert.deepEqual(writes,[]);
 await h.beginHomeworkSync('同步作业');await h.closeHomework();
 assert.equal(h.homeworkSyncRequested,false);assert.equal(h.thinking,false);assert.equal(h.selectedTab,3);
 assert.equal(writes.filter(x=>x[0]==='reply').length,1);
 await h.receiveHomeworkResult('session-1:2','过期回调',false);
 assert.equal(writes.filter(x=>x[0]==='reply'||x[0]==='update').length,1);
});
test('missing timetable and result storage failure leave chat sync retryable',async()=>{
 const {h,writes}=homeworkHost();const read=h.repository.readSchedule;
 h.repository.readSchedule=async()=>undefined;
 await h.beginHomeworkSync('同步作业');assert.equal(h.homeworkSyncRequested,false);assert.equal(writes.length,0);
 h.repository.readSchedule=read;await h.beginHomeworkSync('同步作业');
 h.repository.completeTurn=async()=>{throw Error('disk full')};
 await h.receiveHomeworkResult(h.homeworkRequestId,'结果',false);
 assert.equal(h.homeworkSyncRequested,false);assert.equal(h.thinking,false);assert.match(h.notice,/保存失败/);
});

test('chat builder callback retains Index state when ArkUI invokes it with ChatScreen as receiver',async()=>{
 const binding=indexSource.match(/homeworkContent:\s*([^\n]+),/)[1];
 const {createCallback}=await import('data:text/javascript;base64,'+Buffer.from(stripTypeScriptTypes(
  'export function createCallback() { return '+binding+'; }',{mode:'transform'})).toString('base64'));
 const calls=[];
 const parent={homeworkSyncRequested:true,homeworkRequestId:'original-request',
  homeworkAgentCard(){if(this.homeworkSyncRequested) calls.push(this.homeworkRequestId);}};
 const child={homeworkSyncRequested:undefined,homeworkAgentCard:parent.homeworkAgentCard};
 const callback=createCallback.call(parent);
 callback.bind(child)();
 assert.deepEqual(calls,['original-request']);
 parent.homeworkSyncRequested=false;callback.bind(child)();
 assert.equal(calls.length,1);
});

test('disabled sync permission blocks both direct and model-triggered Index entries before writing', async () => {
  const {h,writes}=homeworkHost();
  indexToolProfile.toolPermissions={open_homework_sync:false};
  try {
    await h.beginHomeworkSync('同步学习通作业');
    assert.equal(h.homeworkSyncRequested,false);
    assert.equal(writes.length,0);
    await assert.rejects(h.beginHomeworkFromAgent('session-1',1,1,'同步'),/权限已关闭/);
    assert.equal(writes.length,0);
  } finally { delete indexToolProfile.toolPermissions; }
});
