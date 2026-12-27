import assert from 'node:assert/strict';
import test from 'node:test';
import { DatabaseSync } from 'node:sqlite';
import { readFile, mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { stripTypeScriptTypes } from 'node:module';
import { api } from './course-agent-test-api.mjs';

const parts = await Promise.all(['models/KnowledgeModels.ets','services/StudyDatabaseAccess.ets',
  'services/KnowledgeSearch.ets','services/KnowledgeStore.ets'].map(async path =>
    (await readFile(new URL('../entry/src/main/ets/'+path,import.meta.url),'utf8')).replace(/^import[^\n]+\n/gm,'')));
const { KnowledgeStore } = await import('data:text/javascript;base64,'+
  Buffer.from(stripTypeScriptTypes(parts.join('\n'),{mode:'transform'})).toString('base64'));
function port(db) {
  return {async execute(sql,args){db.prepare(sql).run(...args);},async query(sql,args){return db.prepare(sql).all(...args);},
    async begin(){db.exec('BEGIN');},async commit(){db.exec('COMMIT');},async rollback(){db.exec('ROLLBACK');}};
}

test('actual PDF.js extracted pages become course-scoped hits and durable citations after restart/deletion',async()=>{
  const pages=(JSON.parse(await readFile(new URL('./fixtures/course-knowledge/pdf-pages.json',import.meta.url),'utf8'))).pages;
  const directory=await mkdtemp(join(tmpdir(),'study-rag-roundtrip-'));
  let knowledgeDb,chatDb;
  try {
    knowledgeDb=new DatabaseSync(join(directory,'knowledge.db'));
    const library=new KnowledgeStore(port(knowledgeDb));await library.initialize();
    const document=await library.importDocument({courseId:'net',courseName:'计算机网络',title:'解析验证样例.pdf',
      source:'personal',format:'pdf',pages,text:pages.map(page=>page.text).join('\n\n'),filePath:'/private/knowledge-files/sample.pdf'});
    await library.importDocument({courseId:'other',courseName:'其他课程',title:'流量控制',source:'personal',format:'txt',
      text:'流量控制和拥塞控制是其他课程的对比样例，不应作为计算机网络资料引用。'});
    const tool=new api.KnowledgeTools(()=>library,()=>true,'请用计算机网络的资料讲解流量控制和拥塞控制');
    const result=JSON.parse(await tool.execute('search_course_knowledge',JSON.stringify({query:'流量控制和拥塞控制',courseName:'计算机网络'}),'pdf-query'));
    assert.equal(result.status,'ok');assert.ok(result.data.length>0);
    assert.ok(result.data.every(hit=>hit.courseId==='net'));
    assert.equal(result.data[0].page,1);
    assert.match(result.data[0].text,/接收方缓冲区/);
    const answer=api.appendKnowledgeCitations('二者关注对象不同，发送窗口还受较小窗口限制。[K1]',tool.hits,'saved-answer');
    assert.doesNotMatch(answer,/\/private/);
    chatDb=new DatabaseSync(join(directory,'studyhelper.db'));
    let repository=new api.StudyRepository(port(chatDb));await repository.initialize([]);
    const conversation=await repository.createSession('cloud','fixture-model',[]);
    const sessionId=conversation.session.id;
    await repository.appendUserMessage(sessionId,{id:1,role:'user',text:'解释流量控制与拥塞控制',createdAt:1});
    await repository.completeTurn(sessionId,1,{id:2,role:'assistant',text:answer,createdAt:2},true,0,false);
    chatDb.close();chatDb=new DatabaseSync(join(directory,'studyhelper.db'));
    repository=new api.StudyRepository(port(chatDb));await repository.initialize([]);
    const restored=await repository.openSession(sessionId);
    const saved=restored.messages.find(message=>message.role==='assistant').text;
    const citation=api.resolveKnowledgeCitation(saved,'knowledge://K1');
    assert.equal(citation.documentId,document.id);assert.equal(citation.page,1);
    assert.match(citation.excerpt,/接收方缓冲区/);
    assert.deepEqual(await library.removeDocument(document.id),['/private/knowledge-files/sample.pdf']);
    assert.equal(await library.getDocument(citation.documentId,citation.revisionId),undefined);
    assert.equal(api.resolveKnowledgeCitation(saved,'knowledge://K1').excerpt,citation.excerpt);
    assert.equal(await library.search('流量控制','net').then(hits=>hits.length),0);
    assert.equal((await library.listDocuments('other')).length,1);
  } finally {knowledgeDb?.close();chatDb?.close();await rm(directory,{recursive:true,force:true});}
});
