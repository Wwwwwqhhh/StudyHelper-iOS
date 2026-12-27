import { StudyDatabase, StudyRow } from '../models/StudyPersistenceModels';
import { StudyDatabaseAccess } from './StudyDatabaseAccess';
import { ChaoxingWrongImportScope } from '../models/WrongQuestionModels';
import { WrongQuestion, WrongQuestionFolder, WrongQuestionInput, WrongQuestionContent, WrongQuestionAttempt, WrongQuestionReviewState, ChaoxingWrongImportResult, WrongQuestionExampleFolder, wrongQuestionFolderNameError, wrongQuestionTime } from '../models/WrongQuestionModels';
import { scheduleWrongQuestionReview } from './WrongQuestionReview';
import { LearningMistake, learningQuestionKey } from '../models/LearningNotebookModels';
import { separateLegacyWrongQuestionAnalysis, wrongQuestionNotesWithoutMath, WrongQuestionSeparatedText } from './WrongQuestionAnalysisService';

async function learningSourceLabel(db: StudyDatabase,sessionId: string,messageId: number,fallbackTime: number): Promise<string> {
  const rows: StudyRow[]=await db.query("SELECT s.created_at AS session_time,m.created_at AS message_time,p.value AS chat_mode,t.value AS tutoring FROM sessions s LEFT JOIN messages m ON m.session_id=s.id AND m.id=? AND m.role='user' LEFT JOIN app_state p ON p.key='chat-mode:'||s.id LEFT JOIN app_state t ON t.key='tutoring:'||s.id WHERE s.id=?",[messageId,sessionId]);


  if(!rows.length)return '来源会话：收录于 '+wrongQuestionTime(fallbackTime)+' · 学习对话（原会话已删除）';
  const row: StudyRow=rows[0];
  const mode: string=row['chat_mode']==='exam'?'考前复习':row['chat_mode']==='deep'?'深度学习':row['chat_mode']==='regular'?'常规聊天':typeof row['tutoring']==='string'?'深度学习':'学习对话';
  return '来源会话：'+wrongQuestionTime((row['message_time'] as number)||(row['session_time'] as number))+' · '+mode;
}


export async function initializeWrongQuestionTables(db: StudyDatabase): Promise<void> {
  await db.execute("CREATE TABLE IF NOT EXISTS wrong_folders (id INTEGER PRIMARY KEY,name TEXT NOT NULL,source TEXT NOT NULL,source_key TEXT UNIQUE,created_at INTEGER NOT NULL,sort_type TEXT NOT NULL DEFAULT 'lastAnsweredAt',ascending INTEGER NOT NULL DEFAULT 1)",[]);
  await db.execute('CREATE TABLE IF NOT EXISTS wrong_free_ids (position INTEGER PRIMARY KEY AUTOINCREMENT,id INTEGER NOT NULL UNIQUE)',[]);
  await db.execute("INSERT OR IGNORE INTO app_state VALUES ('wrong-next-folder','1')",[]);
  await db.execute('CREATE TABLE IF NOT EXISTS wrong_questions (id TEXT PRIMARY KEY,folder_id INTEGER NOT NULL,title TEXT NOT NULL,content TEXT NOT NULL,answer TEXT NOT NULL,notes TEXT NOT NULL,_if_answered INTEGER NOT NULL DEFAULT 0,uploaded_at INTEGER NOT NULL,last_answered_at INTEGER,last_wrong_at INTEGER,ease REAL NOT NULL DEFAULT 2.5,repetitions INTEGER NOT NULL DEFAULT 0,interval_days INTEGER NOT NULL DEFAULT 0,due_at INTEGER NOT NULL,wrong_count INTEGER NOT NULL DEFAULT 0,last_graded_at INTEGER,source_key TEXT UNIQUE)',[]);
  await db.execute('CREATE INDEX IF NOT EXISTS wrong_questions_folder ON wrong_questions(folder_id)',[]);
  const columns: StudyRow[]=await db.query('PRAGMA table_info(wrong_questions)',[]);


  if(!columns.some((row: StudyRow): boolean=>row['name']==='source_work'))await db.execute("ALTER TABLE wrong_questions ADD COLUMN source_work TEXT NOT NULL DEFAULT ''",[]);


  if(!columns.some((row: StudyRow): boolean=>row['name']==='answer_images'))await db.execute("ALTER TABLE wrong_questions ADD COLUMN answer_images TEXT NOT NULL DEFAULT '[]'",[]);


  if(!columns.some((row: StudyRow): boolean=>row['name']==='title_pending'))await db.execute('ALTER TABLE wrong_questions ADD COLUMN title_pending INTEGER NOT NULL DEFAULT 0',[]);


  if(!columns.some((row: StudyRow): boolean=>row['name']==='analysis')) {
    await db.execute("ALTER TABLE wrong_questions ADD COLUMN analysis TEXT NOT NULL DEFAULT ''",[]);
  }


  if(!columns.some((row: StudyRow): boolean=>row['name']==='notes_original'))await db.execute("ALTER TABLE wrong_questions ADD COLUMN notes_original TEXT NOT NULL DEFAULT ''",[]);
  const proseMigration: StudyRow[]=await db.query("SELECT value FROM app_state WHERE key='wrong-notes-prose-v1'",[]);


  if(!proseMigration.length) {
    const rows: StudyRow[]=await db.query(columns.some((row: StudyRow): boolean=>row['name']==='analysis')?'SELECT id,notes,analysis FROM wrong_questions':'SELECT id,notes FROM wrong_questions',[]);
    for(const row of rows) {
      const original: string=row['notes'] as string;
      const priorAnalysis: string=(row['analysis'] as string)||'';
      const separated: WrongQuestionSeparatedText=separateLegacyWrongQuestionAnalysis(original);
      const prose: string=separated.notes||priorAnalysis;
      await db.execute('UPDATE wrong_questions SET notes_original=?,notes=?,analysis=? WHERE id=?',
        [original+(priorAnalysis?'\n\n## 旧解析原文\n'+priorAnalysis:''),prose,'',row['id'] as string]);
    }
    await db.execute("INSERT OR REPLACE INTO app_state(key,value) VALUES('wrong-notes-prose-v1','1')",[]);
  }
  const formulaMigration: StudyRow[]=await db.query("SELECT value FROM app_state WHERE key='wrong-notes-formulas-v1'",[]);


  if(!formulaMigration.length) {


    if(columns.some((row: StudyRow): boolean=>row['name']==='notes_original')) {
      const originals: StudyRow[]=await db.query("SELECT id,notes,notes_original FROM wrong_questions WHERE notes_original<>''",[]);
      for(const row of originals) {
        const raw: string=row['notes_original'] as string;
        const restored: string=separateLegacyWrongQuestionAnalysis(raw).notes;
        const current: string=row['notes'] as string;



        if(current===wrongQuestionNotesWithoutMath(restored)||current===wrongQuestionNotesWithoutMath(raw))
          await db.execute('UPDATE wrong_questions SET notes=? WHERE id=?',[restored,row['id'] as string]);
      }
    }
    await db.execute("INSERT OR REPLACE INTO app_state(key,value) VALUES('wrong-notes-formulas-v1','1')",[]);
  }
  const sourceMigration: StudyRow[]=await db.query("SELECT value FROM app_state WHERE key='wrong-learning-source-label-v1'",[]);


  if(!sourceMigration.length) {
    const rows: StudyRow[]=await db.query("SELECT id,notes,uploaded_at FROM wrong_questions WHERE source_key LIKE 'learning:%' AND notes LIKE '%来源会话：%'",[]);
    for(const row of rows) {
      const notes: string=row['notes'] as string;
      const source: RegExpMatchArray|null=notes.match(/^来源会话：([^\r\n，]+)，消息：(\d+)[ \t]*$/m);


      if(source) {
        const label: string=await learningSourceLabel(db,source[1],Number(source[2]),row['uploaded_at'] as number);
        await db.execute('UPDATE wrong_questions SET notes=? WHERE id=?',[notes.replace(source[0],label),row['id'] as string]);
      }
    }
    await db.execute("INSERT OR REPLACE INTO app_state(key,value) VALUES('wrong-learning-source-label-v1','1')",[]);
  }
  await db.execute('CREATE TABLE IF NOT EXISTS wrong_read_works (work_key TEXT PRIMARY KEY,read_at INTEGER NOT NULL)',[]);
  await db.execute('CREATE TABLE IF NOT EXISTS wrong_selected_courses (account_ref TEXT PRIMARY KEY,course_keys TEXT NOT NULL)',[]);
  await db.execute('CREATE TABLE IF NOT EXISTS wrong_attempts (id TEXT PRIMARY KEY,question_id TEXT NOT NULL,content TEXT NOT NULL,submitted_at INTEGER NOT NULL,correct INTEGER)',[]);
  await db.execute('CREATE TABLE IF NOT EXISTS wrong_latest_wrong (question_id TEXT PRIMARY KEY,attempt_id TEXT NOT NULL)',[]);
  await db.execute('CREATE TABLE IF NOT EXISTS wrong_answer_drafts (question_id TEXT PRIMARY KEY,content TEXT NOT NULL)',[]);
  await db.execute('CREATE TABLE IF NOT EXISTS wrong_initial_answers (question_id TEXT PRIMARY KEY,content TEXT NOT NULL)',[]);
  await db.execute('CREATE TABLE IF NOT EXISTS wrong_image_cleanup (path TEXT PRIMARY KEY)',[]);
}

interface LearningNotebookQuestion { title: string; question: string; notes: string; wrongCount: number; dueAt: number; truncated: boolean; hasImages: boolean; }
interface LearningNotebookFolders { folders: StudyRow[]; truncated: boolean; }
interface LearningNotebookFolderContent { folderId: number; name: string; questions: LearningNotebookQuestion[]; truncated: boolean; }
interface LearningNotebookFolderIdentity { id: number; name: string; }
function wrongId(prefix: string): string { return prefix+Date.now().toString()+'-'+Math.floor(Math.random()*1000000000).toString(); }
export function validateWrongQuestionContent(content: WrongQuestionContent,allowEmpty: boolean=false): void {


  if (!content || typeof content.text !== 'string' || !Array.isArray(content.images) ||
    content.images.some((p: string): boolean => typeof p !== 'string' || p.trim().length === 0) ||
    (!allowEmpty && !content.text.trim() && content.images.length === 0)) throw new Error('题目或回答内容不能为空');
}
function questionFromRow(row: StudyRow): WrongQuestion {
  return { id:row['id'] as string, folderId:row['folder_id'] as number,title:row['title'] as string,
    content:JSON.parse(row['content'] as string) as WrongQuestionContent,answer:row['answer'] as string,notes:row['notes'] as string,analysis:(row['analysis'] as string)||'',
    _if_answered:row['_if_answered']===1,uploadedAt:row['uploaded_at'] as number,
    lastAnsweredAt:row['last_answered_at'] as number|null,lastWrongAt:row['last_wrong_at'] as number|null,
    sourceKey:(row['source_key'] as string)||'',sourceWork:(row['source_work'] as string)||'',answerImages:JSON.parse((row['answer_images'] as string)||'[]') as string[],titlePending:row['title_pending']===1,
    review:{ease:row['ease'] as number,repetitions:row['repetitions'] as number,
      intervalDays:row['interval_days'] as number,dueAt:row['due_at'] as number,wrongCount:row['wrong_count'] as number,lastGradedAt:row['last_graded_at'] as number|null} };
}

export class WrongQuestionStore {
  private db: StudyDatabase;
  private access: StudyDatabaseAccess;
  private answerGenerator: ((input: WrongQuestionInput,isCancelled?: () => boolean) => Promise<string>) | undefined = undefined;
  setAnswerGenerator(generate: (input: WrongQuestionInput,isCancelled?: () => boolean) => Promise<string>): void {this.answerGenerator=generate;}

  async prepareAnswers(items: WrongQuestionInput[],isCancelled: () => boolean=(): boolean=>false): Promise<void> {
    for(const item of items) {


      if(isCancelled())throw new Error('答案生成已取消');


      if(item.analysis?.trim()||this.answerGenerator===undefined)continue;


      if(item.sourceKey&&await this.hasSource(item.sourceKey))continue;
      try {
        const answer: string=(await this.answerGenerator(item,isCancelled)).trim();


        if(isCancelled())throw new Error('答案生成已取消');


        if(answer&&answer.length<=20000)item.analysis=answer;
      } catch {                      }


      if(isCancelled())throw new Error('答案生成已取消');
    }
  }
  constructor(db: StudyDatabase, access: StudyDatabaseAccess) { this.db=db; this.access=access; }
  readImportScope(account: string): Promise<ChaoxingWrongImportScope> {
    return this.access.serialized(async(): Promise<ChaoxingWrongImportScope>=>{
      const rows: StudyRow[]=await this.db.query('SELECT academic_term FROM current_schedule WHERE id=1',[]);
      const titles: StudyRow[]=await this.db.query('SELECT DISTINCT title FROM schedule_entries',[]);


      if(!rows.length||!titles.length)throw new Error('请先保存本学期课表，再导入学习通错题');
      const term: string=rows[0]['academic_term'] as string;
      const bindings: StudyRow[]=await this.db.query('SELECT remote_key FROM homework_bindings WHERE account_ref=? AND term=? AND course IN (SELECT title FROM schedule_entries)',[account,term]);
      return {term,titles:titles.map((row: StudyRow): string=>row['title'] as string),bindings:bindings.map((row: StudyRow): string=>row['remote_key'] as string)};
    });
  }
  learningContext(folderId: number, subject: string): Promise<string> {
    return this.access.serialized(async () => {


      if (!Number.isSafeInteger(folderId) || folderId < 0 || subject.length > 80) throw new Error('错题夹查询参数无效');


      if (folderId === 0) {
        const rows: StudyRow[] = await this.db.query("SELECT f.id,f.name,(SELECT COUNT(*) FROM wrong_questions q WHERE q.folder_id=f.id) AS count FROM wrong_folders f WHERE f.name='学习对话错题' OR ? = ? OR instr(lower(f.name),lower(?)) > 0 ORDER BY f.id LIMIT 41", [subject,'',subject]);
        const data: LearningNotebookFolders = { folders: rows.slice(0,40), truncated: rows.length > 40 };
        return JSON.stringify({ status: 'ok', data: data, message: '按需选择相关错题夹读取；未查询的内容不代表不存在。', actionId: '' });
      }
      const folder: StudyRow = await this.requireFolder(folderId);
      const rows: StudyRow[] = await this.db.query("SELECT title,content,notes,analysis,wrong_count,last_wrong_at,last_graded_at,due_at FROM wrong_questions WHERE folder_id=? AND (?='' OR instr(lower(title||' '||content||' '||notes||' '||analysis),lower(?))>0) ORDER BY wrong_count DESC,uploaded_at DESC LIMIT 9", [folderId,subject,subject]);
      const questions: LearningNotebookQuestion[] = rows.slice(0,8).map((row: StudyRow): LearningNotebookQuestion => {
        const content: WrongQuestionContent = JSON.parse(row['content'] as string) as WrongQuestionContent;
        const context: string=(row['notes'] as string)+'\n'+((row['analysis'] as string)||'');
        return { title: (row['title'] as string).slice(0,120), question: content.text.slice(0,1000), notes: context.slice(0,700),
          wrongCount: row['wrong_count'] as number, dueAt: row['due_at'] as number, truncated: content.text.length > 1000 || context.length > 700,
          hasImages: content.images.length > 0 };
      });
      const data: LearningNotebookFolderContent = { folderId: folderId, name: folder['name'] as string, questions: questions, truncated: rows.length > 8 };
      return JSON.stringify({ status: 'ok', data: data,
        message: '仅为有限文字样本，图片未读取；错题与待巩固题不等同于长期能力结论。', actionId: '' });
    });
  }


  async saveLearningMistakesInTransaction(sessionId: string, userId: number, items: LearningMistake[]): Promise<void> {


    if (items.length === 0) return;
    const sourceLabel: string=await learningSourceLabel(this.db,sessionId,userId,Date.now());
    const rows: StudyRow[] = await this.db.query('SELECT id,name FROM wrong_folders ORDER BY id', []);
    const folders: LearningNotebookFolderIdentity[] = rows.map((row: StudyRow): LearningNotebookFolderIdentity => ({ id: row['id'] as number, name: row['name'] as string }));
    const free: StudyRow[] = await this.db.query('SELECT * FROM wrong_free_ids ORDER BY position DESC', []);
    const counter: StudyRow[] = await this.db.query("SELECT value FROM app_state WHERE key='wrong-next-folder'", []);
    let nextId: number = Number(counter[0]['value']);
    let usedFree: number = 0;
    const seen: string[] = [];
    for (const item of items) {
      const sourceKey: string = 'learning:' + sessionId + ':' + learningQuestionKey(item.question);


      if (seen.includes(sourceKey)) continue;
      seen.push(sourceKey);
      const existing: StudyRow[] = await this.db.query('SELECT id FROM wrong_questions WHERE source_key=?', [sourceKey]);


      if (existing.length > 0) {
        const questionId: string = existing[0]['id'] as string;
        const now: number = Date.now();
        await this.db.execute('INSERT INTO wrong_attempts VALUES(?,?,?,?,?)', [wrongId('attempt-'),questionId,JSON.stringify({ text: item.userAnswer, images: [] }),now,item.verdict === 'wrong' ? 0 : null]);

        await this.db.execute('UPDATE wrong_questions SET _if_answered=0,due_at=?,wrong_count=wrong_count+?,last_answered_at=CASE WHEN ?=1 THEN ? ELSE last_answered_at END,last_wrong_at=CASE WHEN ?=1 THEN ? ELSE last_wrong_at END,last_graded_at=CASE WHEN ?=1 THEN ? ELSE last_graded_at END WHERE id=?',
          [now,item.verdict === 'wrong' ? 1 : 0,item.verdict === 'wrong' ? 1 : 0,now,item.verdict === 'wrong' ? 1 : 0,now,item.verdict === 'wrong' ? 1 : 0,now,questionId]);
        continue;
      }
      const name: string = '学习对话错题';
      let folder: LearningNotebookFolderIdentity | undefined = folders.find((row: LearningNotebookFolderIdentity): boolean => learningQuestionKey(row.name).toLowerCase() === learningQuestionKey(name).toLowerCase());


      if (folder === undefined) {
        const folderId: number = usedFree < free.length ? free[usedFree++]['id'] as number : nextId++;
        await this.db.execute('DELETE FROM wrong_free_ids WHERE id=?', [folderId]);
        await this.db.execute("INSERT INTO wrong_folders(id,name,source,source_key,created_at) VALUES(?,?,'manual',NULL,?)", [folderId,name,Date.now()]);
        const created: LearningNotebookFolderIdentity = { id: folderId, name: name };
        folder = created; folders.push(created);
      }
      const notes: string = (item.verdict === 'wrong' ? '学习对话 · AI判为答错' : '学习对话 · 待巩固（用户明确表示不会，未计为答错）') +
        '\n科目：' + item.subject + '\n知识点：' + item.knowledgePoints.join('、') + '\n判定与讲解：' + item.explanation + '\n'+sourceLabel;
      const question: WrongQuestion = await this.insertQuestion(folder.id, { title: item.title, content: { text: item.question, images: [] },
        answer: item.answer, analysis: '正确结果：'+item.answer+'\n\n解法：\n'+item.explanation, notes:notes, sourceKey: sourceKey, initialAnswer: { text: item.userAnswer, images: [] } });
      const now: number = Date.now();
      await this.db.execute('INSERT INTO wrong_attempts VALUES(?,?,?,?,?)', [wrongId('attempt-'),question.id,JSON.stringify({ text: item.userAnswer, images: [] }),now,item.verdict === 'wrong' ? 0 : null]);
      await this.db.execute('UPDATE wrong_questions SET last_answered_at=?,last_wrong_at=?,wrong_count=?,last_graded_at=? WHERE id=?',
        [item.verdict === 'wrong' ? now : null,item.verdict === 'wrong' ? now : null,item.verdict === 'wrong' ? 1 : 0,item.verdict === 'wrong' ? now : null,question.id]);
    }
    await this.db.execute("UPDATE app_state SET value=? WHERE key='wrong-next-folder'", [nextId.toString()]);
  }
  listFolders(): Promise<WrongQuestionFolder[]> {
    return this.access.serialized(async () => {
      const rows: StudyRow[] = await this.db.query('SELECT f.*,(SELECT COUNT(*) FROM wrong_questions q WHERE q.folder_id=f.id) AS count FROM wrong_folders f ORDER BY f.id',[]);
      return rows.map((r: StudyRow): WrongQuestionFolder => ({id:r['id'] as number,name:r['name'] as string,source:r['source'] as string,
        sourceKey:(r['source_key'] as string)||'',createdAt:r['created_at'] as number,sortType:r['sort_type'] as string,ascending:r['ascending']===1,count:r['count'] as number}));
    });
  }
  private async insertFolder(name: string, source: string, sourceKey: string): Promise<number> {
    const nameError: string=wrongQuestionFolderNameError(name);if(nameError)throw new Error(nameError);
    const free: StudyRow[] = await this.db.query('SELECT * FROM wrong_free_ids ORDER BY position DESC LIMIT 1',[]);
    let id: number;


    if (free.length) { id=free[0]['id'] as number; await this.db.execute('DELETE FROM wrong_free_ids WHERE id=?',[id]); }
    else {
      const counter: StudyRow[] = await this.db.query("SELECT value FROM app_state WHERE key='wrong-next-folder'",[]);
      id=Number(counter[0]['value']);await this.db.execute("UPDATE app_state SET value=? WHERE key='wrong-next-folder'",[(id+1).toString()]);
    }
    await this.db.execute('INSERT INTO wrong_folders(id,name,source,source_key,created_at) VALUES(?,?,?,?,?)',[id,name.trim(),source,sourceKey||null,Date.now()]);
    return id;
  }
  async createFolder(name: string): Promise<WrongQuestionFolder> {
    const id: number = await this.access.serialized(() => this.access.transaction(() => this.insertFolder(name,'manual','')));
    const folders: WrongQuestionFolder[] = await this.listFolders();
    const folder: WrongQuestionFolder|undefined = folders.find((f: WrongQuestionFolder): boolean => f.id===id);


    if (folder===undefined) throw new Error('错题夹已删除');
    return folder;
  }
  renameFolder(id: number,name: string): Promise<void> {
    return this.access.serialized(async () => { const nameError: string=wrongQuestionFolderNameError(name);if(nameError)throw new Error(nameError);
      await this.requireFolder(id);await this.db.execute('UPDATE wrong_folders SET name=? WHERE id=?',[name.trim(),id]); });
  }
  private async requireFolder(id: number): Promise<StudyRow> {
    const rows: StudyRow[] = await this.db.query('SELECT * FROM wrong_folders WHERE id=?',[id]);


    if (!rows.length) throw new Error('错题夹不存在'); return rows[0];
  }
  private async removeFolder(id: number,recycle: boolean): Promise<void> {
    const questions: StudyRow[]=await this.db.query('SELECT answer_images,source_work FROM wrong_questions WHERE folder_id=?',[id]);
    for(const question of questions){
      for(const path of JSON.parse(question['answer_images'] as string) as string[])await this.db.execute('INSERT OR IGNORE INTO wrong_image_cleanup VALUES(?)',[path]);


      if(question['source_work'])await this.db.execute('DELETE FROM wrong_read_works WHERE work_key=?',[question['source_work'] as string]);
    }
    const rows: StudyRow[] = await this.db.query('SELECT content FROM wrong_questions WHERE folder_id=? UNION ALL SELECT a.content FROM wrong_attempts a JOIN wrong_questions q ON a.question_id=q.id WHERE q.folder_id=? UNION ALL SELECT a.content FROM wrong_answer_drafts a JOIN wrong_questions q ON a.question_id=q.id WHERE q.folder_id=? UNION ALL SELECT a.content FROM wrong_initial_answers a JOIN wrong_questions q ON a.question_id=q.id WHERE q.folder_id=?',[id,id,id,id]);
    for (const r of rows) {
      const c: WrongQuestionContent = JSON.parse(r['content'] as string) as WrongQuestionContent;
      for(const path of c.images) await this.db.execute('INSERT OR IGNORE INTO wrong_image_cleanup VALUES(?)',[path]);
    }
    await this.db.execute('DELETE FROM wrong_latest_wrong WHERE question_id IN (SELECT id FROM wrong_questions WHERE folder_id=?)',[id]);
    await this.db.execute('DELETE FROM wrong_attempts WHERE question_id IN (SELECT id FROM wrong_questions WHERE folder_id=?)',[id]);
    await this.db.execute('DELETE FROM wrong_answer_drafts WHERE question_id IN (SELECT id FROM wrong_questions WHERE folder_id=?)',[id]);
    await this.db.execute('DELETE FROM wrong_initial_answers WHERE question_id IN (SELECT id FROM wrong_questions WHERE folder_id=?)',[id]);
    await this.db.execute('DELETE FROM wrong_questions WHERE folder_id=?',[id]);
    await this.db.execute('DELETE FROM wrong_folders WHERE id=?',[id]);


    if(recycle)await this.db.execute('INSERT INTO wrong_free_ids(id) VALUES(?)',[id]);
  }
  deleteFolder(id: number): Promise<void> {
    return this.access.serialized(() => this.access.transaction(async () => {
      const folder: StudyRow = await this.requireFolder(id);


      if(folder['source']==='chaoxing')throw new Error('学习通错题夹只能通过清空全部移除');
      await this.removeFolder(id,true);
    }));
  }
  clearFolders(): Promise<void> {
    return this.access.serialized(() => this.access.transaction(async () => {
      const rows: StudyRow[] = await this.db.query('SELECT id FROM wrong_folders',[]);
      for(const row of rows)await this.removeFolder(row['id'] as number,false);
      await this.db.execute('DELETE FROM wrong_free_ids',[]);
      await this.db.execute('DELETE FROM wrong_read_works',[]);
      await this.db.execute('DELETE FROM wrong_selected_courses',[]);
      await this.db.execute("UPDATE app_state SET value='1' WHERE key='wrong-next-folder'",[]);

      await this.db.execute("INSERT OR REPLACE INTO app_state VALUES ('wrong-examples-initialized','1')",[]);
    }));
  }
  needsExampleSeed(): Promise<boolean> {
    return this.access.serialized(async()=> (await this.db.query("SELECT value FROM app_state WHERE key='wrong-examples-initialized'",[])).length===0);
  }
  seedExamplesIfNeeded(examples: WrongQuestionExampleFolder[]): Promise<boolean> {
    return this.access.serialized(()=>this.access.transaction(async()=>{


      if((await this.db.query("SELECT value FROM app_state WHERE key='wrong-examples-initialized'",[])).length)return false;
      const free: StudyRow[]=await this.db.query('SELECT id FROM wrong_free_ids ORDER BY position DESC',[]);
      const counter: StudyRow[]=await this.db.query("SELECT value FROM app_state WHERE key='wrong-next-folder'",[]);
      let nextId: number=Number(counter[0]['value']);
      const now: number=Date.now();
      for(let index: number=0;index<examples.length;index++){
        const group: WrongQuestionExampleFolder=examples[index];

        const id: number=index<free.length?free[index]['id'] as number:nextId++;


        if(index<free.length)await this.db.execute('DELETE FROM wrong_free_ids WHERE id=?',[id]);
        await this.db.execute("INSERT INTO wrong_folders(id,name,source,source_key,created_at) VALUES(?,?,'manual',NULL,?)",[id,group.name,now]);
        for(const example of group.questions){
          const question: WrongQuestion=await this.insertQuestion(id,example.input);
          await this.db.execute('UPDATE wrong_questions SET uploaded_at=?,last_answered_at=?,last_wrong_at=?,wrong_count=?,ease=?,due_at=? WHERE id=?',
            [example.uploadedAt,example.lastAnsweredAt,example.lastWrongAt,example.lastWrongAt===null?0:1,example.lastWrongAt===null?2.5:1.96,now,question.id]);
        }
      }
      await this.db.execute("UPDATE app_state SET value=? WHERE key='wrong-next-folder'",[nextId.toString()]);
      await this.db.execute("INSERT INTO app_state VALUES ('wrong-examples-initialized','1')",[]);
      return true;
    }));
  }
  saveSort(id: number,type: string,ascending: boolean): Promise<void> {
    return this.access.serialized(async () => { this.sortColumn(type);await this.requireFolder(id);
      await this.db.execute('UPDATE wrong_folders SET sort_type=?,ascending=? WHERE id=?',[type,ascending?1:0,id]); });
  }
  private sortColumn(type: string): string {


    if(type==='uploadedAt')return 'uploaded_at';if(type==='lastAnsweredAt')return 'last_answered_at';


    if(type==='lastWrongAt')return 'last_wrong_at';throw new Error('未知时间类型');
  }
  listQuestions(folderId: number): Promise<WrongQuestion[]> {
    return this.access.serialized(async () => { const f: StudyRow = await this.requireFolder(folderId);
      const column: string = this.sortColumn(f['sort_type'] as string);
      const rows: StudyRow[] = await this.db.query('SELECT * FROM wrong_questions WHERE folder_id=? ORDER BY '+column+(f['ascending']===1?' ASC':' DESC')+',id ASC',[folderId]);
      return rows.map(questionFromRow);
    });
  }
  private async insertQuestion(folderId: number,input: WrongQuestionInput): Promise<WrongQuestion> {
    validateWrongQuestionContent(input.content);if(!input.title.trim())throw new Error('请填写题目标题');
    const id: string = wrongId('q-');const now: number = Date.now();
    const answerImages: string[]=input.answerImages||[];
    validateWrongQuestionContent({text:'',images:answerImages},true);
    const notes: string=input.notes||'';
    await this.db.execute('INSERT INTO wrong_questions(id,folder_id,title,content,answer,notes,uploaded_at,due_at,source_key,source_work,answer_images,title_pending,analysis,notes_original) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [id,folderId,input.title.trim(),JSON.stringify(input.content),input.answer||'',notes,now,now,input.sourceKey||null,input.sourceWork||'',JSON.stringify(answerImages),input.titlePending?1:0,input.analysis||'',input.notes||'']);


    if(input.initialAnswer!==undefined){
      validateWrongQuestionContent(input.initialAnswer);
      await this.db.execute('INSERT INTO wrong_initial_answers VALUES(?,?)',[id,JSON.stringify(input.initialAnswer)]);
    }

    return {id,folderId,title:input.title.trim(),content:JSON.parse(JSON.stringify(input.content)) as WrongQuestionContent,
      answer:input.answer||'',notes:notes,analysis:input.analysis||'',_if_answered:false,uploadedAt:now,lastAnsweredAt:null,lastWrongAt:null,
      sourceKey:input.sourceKey||'',sourceWork:input.sourceWork||'',answerImages:answerImages.slice(),titlePending:input.titlePending===true,
      review:{ease:2.5,repetitions:0,intervalDays:0,dueAt:now,wrongCount:0,lastGradedAt:null}};
  }
  async createQuestion(folderId: number,input: WrongQuestionInput): Promise<WrongQuestion> {
    validateWrongQuestionContent(input.content);if(!input.title.trim())throw new Error('请填写题目标题');
    await this.prepareAnswers([input]);
    return this.access.serialized(() => this.access.transaction(async () => {await this.requireFolder(folderId);return this.insertQuestion(folderId,input);}));
  }
  deleteQuestion(folderId: number,id: string): Promise<void> {
    return this.access.serialized(()=>this.access.transaction(async()=>{
      await this.requireFolder(folderId);
      const question: WrongQuestion|undefined=await this.findQuestion(id);


      if(question===undefined)throw new Error('错题不存在');


      if(question.folderId!==folderId)throw new Error('错题不属于当前错题夹');


      if(question.sourceWork)await this.db.execute('DELETE FROM wrong_read_works WHERE work_key=?',[question.sourceWork]);
      for(const path of question.answerImages)await this.db.execute('INSERT OR IGNORE INTO wrong_image_cleanup VALUES(?)',[path]);
      const rows: StudyRow[]=await this.db.query('SELECT content FROM wrong_questions WHERE id=? UNION ALL SELECT content FROM wrong_attempts WHERE question_id=? UNION ALL SELECT content FROM wrong_answer_drafts WHERE question_id=? UNION ALL SELECT content FROM wrong_initial_answers WHERE question_id=?',[id,id,id,id]);
      for(const row of rows){
        const content: WrongQuestionContent=JSON.parse(row['content'] as string) as WrongQuestionContent;
        for(const path of content.images)await this.db.execute('INSERT OR IGNORE INTO wrong_image_cleanup VALUES(?)',[path]);
      }
      await this.db.execute('DELETE FROM wrong_latest_wrong WHERE question_id=?',[id]);
      await this.db.execute('DELETE FROM wrong_attempts WHERE question_id=?',[id]);
      await this.db.execute('DELETE FROM wrong_answer_drafts WHERE question_id=?',[id]);
      await this.db.execute('DELETE FROM wrong_initial_answers WHERE question_id=?',[id]);
      await this.db.execute('DELETE FROM wrong_questions WHERE id=?',[id]);
    }));
  }
  hasSource(sourceKey: string): Promise<boolean> {
    return this.access.serialized(async()=> (await this.db.query('SELECT id FROM wrong_questions WHERE source_key=?',[sourceKey])).length>0);
  }
  importChaoxingQuestions(name: string,courseKey: string,items: WrongQuestionInput[]): Promise<ChaoxingWrongImportResult> {
    return this.access.serialized(()=>this.access.transaction(()=>this.insertChaoxingBatch(name,courseKey,items)));
  }
  private async insertChaoxingBatch(name: string,courseKey: string,items: WrongQuestionInput[]): Promise<ChaoxingWrongImportResult> {
      const pending: WrongQuestionInput[]=[];
      for(const item of items){
        validateWrongQuestionContent(item.content);


        if(!item.title.trim()||!item.sourceKey||!item.sourceKey.startsWith(courseKey+':'))throw new Error('学习通错题来源标识无效');
        const exists: StudyRow[]=await this.db.query('SELECT id FROM wrong_questions WHERE source_key=?',[item.sourceKey]);


        if(!exists.length&&!pending.some((p: WrongQuestionInput): boolean=>p.sourceKey===item.sourceKey))pending.push(item);
      }
      const folders: StudyRow[]=await this.db.query('SELECT id FROM wrong_folders WHERE source_key=?',[courseKey]);


      if(!pending.length){const empty: ChaoxingWrongImportResult={imported:0,folderId:folders.length?folders[0]['id'] as number:null,sourceKeys:[]};return empty;}
      const folderId: number=folders.length?folders[0]['id'] as number:await this.insertFolder(name,'chaoxing',courseKey);
      const keys: string[]=[];
      for(const item of pending){await this.insertQuestion(folderId,item);keys.push(item.sourceKey as string);}
      const result: ChaoxingWrongImportResult={imported:keys.length,folderId,sourceKeys:keys};return result;
  }
  isWorkRead(workKey: string): Promise<boolean> {
    return this.access.serialized(async()=> (await this.db.query('SELECT work_key FROM wrong_read_works WHERE work_key=?',[workKey])).length>0);
  }

  adoptLegacyChaoxingCourse(courseKey: string,legacyCourseKey: string): Promise<void> {
    return this.access.serialized(()=>this.access.transaction(async()=>{


      if(courseKey===legacyCourseKey)return;


      if(!/^cx:\d+:\d+:\d+$/.test(courseKey)||!/^cx:\d+:\d+:\d+$/.test(legacyCourseKey)||courseKey.split(':').slice(2).join(':')!==legacyCourseKey.split(':').slice(2).join(':'))throw new Error('旧课程来源对应关系无效');
      const legacy: StudyRow[]=await this.db.query("SELECT * FROM wrong_folders WHERE source='chaoxing' AND source_key=?",[legacyCourseKey]);


      if(!legacy.length)return;
      const folderId: number=legacy[0]['id'] as number;
      const target: StudyRow[]=await this.db.query("SELECT id FROM wrong_folders WHERE source='chaoxing' AND source_key=?",[courseKey]);
      const rows: StudyRow[]=await this.db.query('SELECT id,source_key FROM wrong_questions WHERE folder_id=?',[folderId]);
      const canonical: StudyRow[]=await this.db.query('SELECT source_key FROM wrong_questions WHERE substr(source_key,1,?)=?',[courseKey.length+1,courseKey+':']);
      const keys: string[]=canonical.map((row: StudyRow): string=>row['source_key'] as string);
      for(const row of rows){
        const oldKey: string=(row['source_key'] as string)||'';if(!oldKey.startsWith(legacyCourseKey+':'))continue;
        const key: string=courseKey+oldKey.slice(legacyCourseKey.length);const work: string=key.slice(0,key.lastIndexOf(':'));



        if(keys.includes(key))await this.db.execute('UPDATE wrong_questions SET source_work=? WHERE id=?',[work,row['id'] as string]);
        else{await this.db.execute('UPDATE wrong_questions SET source_key=?,source_work=? WHERE id=?',[key,work,row['id'] as string]);keys.push(key);}
      }


      if(target.length&&target[0]['id']!==folderId){
        const replaced: number=target[0]['id'] as number;
        await this.db.execute('UPDATE wrong_questions SET folder_id=? WHERE folder_id=?',[folderId,replaced]);
        await this.db.execute('DELETE FROM wrong_folders WHERE id=?',[replaced]);
        await this.db.execute('INSERT OR IGNORE INTO wrong_free_ids(id) VALUES(?)',[replaced]);
      }
      await this.db.execute('UPDATE wrong_folders SET source_key=? WHERE id=?',[courseKey,folderId]);
      const works: StudyRow[]=await this.db.query('SELECT work_key,read_at FROM wrong_read_works WHERE substr(work_key,1,?)=?',[legacyCourseKey.length+1,legacyCourseKey+':']);
      for(const row of works){const oldWork: string=row['work_key'] as string;
        await this.db.execute('INSERT OR IGNORE INTO wrong_read_works VALUES(?,?)',[courseKey+oldWork.slice(legacyCourseKey.length),row['read_at'] as number]);
        await this.db.execute('DELETE FROM wrong_read_works WHERE work_key=?',[oldWork]);}
    }));
  }
  importChaoxingWork(name: string,courseKey: string,workKey: string,items: WrongQuestionInput[],isCancelled: () => boolean=()=>false): Promise<ChaoxingWrongImportResult> {
    return this.access.serialized(()=>this.access.transaction(async()=>{


      if(isCancelled())throw new Error('采集已取消');


      if(!workKey.startsWith(courseKey+':')||items.some((item: WrongQuestionInput): boolean=>!item.sourceKey?.startsWith(workKey+':')))throw new Error('学习通作业标识无效');

      const prefix: string=workKey+':';
      await this.db.execute("UPDATE wrong_questions SET source_work=? WHERE source_work='' AND substr(source_key,1,?)=? AND folder_id IN (SELECT id FROM wrong_folders WHERE source='chaoxing' AND source_key=?)",[workKey,prefix.length,prefix,courseKey]);
      const prepared: WrongQuestionInput[]=items.map((item: WrongQuestionInput): WrongQuestionInput=>({title:item.title,content:item.content,answer:item.answer,analysis:item.analysis,notes:item.notes,sourceKey:item.sourceKey,sourceWork:workKey,answerImages:item.answerImages,titlePending:item.titlePending,initialAnswer:item.initialAnswer}));
      const result: ChaoxingWrongImportResult=await this.insertChaoxingBatch(name,courseKey,prepared);
      await this.db.execute('INSERT OR REPLACE INTO wrong_read_works VALUES(?,?)',[workKey,Date.now()]);


      if(isCancelled())throw new Error('采集已取消');return result;
    }));
  }
  readSelectedCourses(account: string): Promise<string[]> {
    return this.access.serialized(async()=>{const rows: StudyRow[]=await this.db.query('SELECT course_keys FROM wrong_selected_courses WHERE account_ref=?',[account]);
      return rows.length?JSON.parse(rows[0]['course_keys'] as string) as string[]:[];});
  }
  saveSelectedCourses(account: string,ids: string[]): Promise<void> {
    return this.access.serialized(()=>this.db.execute('INSERT OR REPLACE INTO wrong_selected_courses VALUES(?,?)',[account,JSON.stringify(ids)]));
  }
  listPendingTitles(courseKey: string=''): Promise<WrongQuestion[]> {
    return this.access.serialized(async()=>{
      const rows: StudyRow[]=await this.db.query('SELECT q.* FROM wrong_questions q JOIN wrong_folders f ON q.folder_id=f.id WHERE q.title_pending=1'+(courseKey?' AND f.source_key=?':''),courseKey?[courseKey]:[]);
      return rows.map(questionFromRow);
    });
  }
  updateTitle(id: string,title: string): Promise<void> {
    return this.access.serialized(async()=>{if(!title.trim())throw new Error('标题不能为空');if(await this.findQuestion(id)===undefined)throw new Error('错题不存在');
      await this.db.execute('UPDATE wrong_questions SET title=?,title_pending=0 WHERE id=?',[title.trim(),id]);});
  }
  private async findQuestion(id: string): Promise<WrongQuestion|undefined> {
    const rows: StudyRow[] = await this.db.query('SELECT * FROM wrong_questions WHERE id=?',[id]);
    return rows.length?questionFromRow(rows[0]):undefined;
  }
  readQuestion(id: string): Promise<WrongQuestion|undefined> { return this.access.serialized(() => this.findQuestion(id)); }
  readAnswerDraft(id: string): Promise<WrongQuestionContent> {
    return this.access.serialized(async()=>{


      if(await this.findQuestion(id)===undefined)throw new Error('错题不存在');
      const rows: StudyRow[]=await this.db.query('SELECT content FROM wrong_answer_drafts WHERE question_id=?',[id]);
      return rows.length?JSON.parse(rows[0]['content'] as string) as WrongQuestionContent:{text:'',images:[]};
    });
  }
  private async queueStoredDraftImages(id: string): Promise<void> {
    const rows: StudyRow[]=await this.db.query('SELECT content FROM wrong_answer_drafts WHERE question_id=?',[id]);
    for(const row of rows){const content: WrongQuestionContent=JSON.parse(row['content'] as string) as WrongQuestionContent;
      for(const path of content.images)await this.db.execute('INSERT OR IGNORE INTO wrong_image_cleanup VALUES(?)',[path]);}
  }
  saveAnswerDraft(id: string,content: WrongQuestionContent): Promise<void> {

    const saved: string=JSON.stringify(content);
    return this.access.serialized(()=>this.access.transaction(async()=>{
      const draft: WrongQuestionContent=JSON.parse(saved) as WrongQuestionContent;validateWrongQuestionContent(draft,true);


      if(await this.findQuestion(id)===undefined)throw new Error('错题不存在');
      await this.queueStoredDraftImages(id);


      if(!draft.text.length&&!draft.images.length)await this.db.execute('DELETE FROM wrong_answer_drafts WHERE question_id=?',[id]);
      else await this.db.execute('INSERT OR REPLACE INTO wrong_answer_drafts VALUES(?,?)',[id,saved]);
    }));
  }
  readLastAnswer(id: string): Promise<WrongQuestionContent|undefined> {
    return this.access.serialized(async()=>{


      if(await this.findQuestion(id)===undefined)throw new Error('错题不存在');
      const attempts: StudyRow[]=await this.db.query('SELECT content FROM wrong_attempts WHERE question_id=? ORDER BY rowid DESC LIMIT 1',[id]);


      if(attempts.length)return JSON.parse(attempts[0]['content'] as string) as WrongQuestionContent;
      const initial: StudyRow[]=await this.db.query('SELECT content FROM wrong_initial_answers WHERE question_id=?',[id]);
      return initial.length?JSON.parse(initial[0]['content'] as string) as WrongQuestionContent:undefined;
    });
  }
  readLastWrongAnswer(id: string): Promise<WrongQuestionContent|undefined> {
    return this.access.serialized(async()=>{


      if(await this.findQuestion(id)===undefined)throw new Error('错题不存在');
      const latest: StudyRow[]=await this.db.query('SELECT a.content FROM wrong_attempts a JOIN wrong_latest_wrong w ON w.attempt_id=a.id WHERE w.question_id=? AND a.correct=0',[id]);


      if(latest.length)return JSON.parse(latest[0]['content'] as string) as WrongQuestionContent;

      const legacy: StudyRow[]=await this.db.query('SELECT content FROM wrong_attempts WHERE question_id=? AND correct=0 ORDER BY rowid DESC LIMIT 1',[id]);


      if(legacy.length)return JSON.parse(legacy[0]['content'] as string) as WrongQuestionContent;
      const initial: StudyRow[]=await this.db.query('SELECT content FROM wrong_initial_answers WHERE question_id=?',[id]);
      return initial.length?JSON.parse(initial[0]['content'] as string) as WrongQuestionContent:undefined;
    });
  }
  updateContent(id: string,content: WrongQuestionContent,reference: boolean=false): Promise<void> {
    const snapshot: string=JSON.stringify(content);
    return this.access.serialized(()=>this.access.transaction(async()=>{
      const value: WrongQuestionContent=JSON.parse(snapshot) as WrongQuestionContent;validateWrongQuestionContent(value,reference);
      const q: WrongQuestion|undefined=await this.findQuestion(id);if(q===undefined)throw new Error('错题不存在');


      if(reference&&q.analysis?.trim())throw new Error('完整答案已固定，不能修改');
      for(const path of reference?q.answerImages:q.content.images)await this.db.execute('INSERT OR IGNORE INTO wrong_image_cleanup VALUES(?)',[path]);


      if(reference)await this.db.execute('UPDATE wrong_questions SET answer=?,answer_images=? WHERE id=?',[value.text,JSON.stringify(value.images),id]);
      else await this.db.execute('UPDATE wrong_questions SET content=? WHERE id=?',[snapshot,id]);
    }));
  }
  updateNotes(id: string,notes: string): Promise<void> {
    return this.access.serialized(async()=>{


      if(await this.findQuestion(id)===undefined)throw new Error('错题不存在');
      await this.db.execute('UPDATE wrong_questions SET notes=?,notes_original=? WHERE id=?',[notes,notes,id]);
    });
  }

  updateFullAnswer(id: string,text: string): Promise<void> {
    return this.access.serialized(async()=>{


      if(text.length>20000)throw new Error('答案不能超过20000字');


      if(await this.findQuestion(id)===undefined)throw new Error('错题不存在');
      await this.db.execute('UPDATE wrong_questions SET analysis=?,answer=? WHERE id=?',[text,text,id]);
    });
  }
  saveAnalysis(id: string,analysis: string): Promise<void> {
    return this.access.serialized(async()=>{


      if(!analysis.trim()||analysis.length>20000)throw new Error('答案为空或过长，请重试');
      const question: WrongQuestion|undefined=await this.findQuestion(id);


      if(question===undefined)throw new Error('错题不存在');


      if(question.analysis?.trim())return;
      await this.db.execute("UPDATE wrong_questions SET analysis=? WHERE id=? AND trim(COALESCE(analysis,''))=''",[analysis.trim(),id]);
    });
  }
  openQuestion(id: string): Promise<WrongQuestion> {
    return this.access.serialized(async () => { const q: WrongQuestion|undefined = await this.findQuestion(id);


      if(q===undefined)throw new Error('错题不存在');await this.db.execute('UPDATE wrong_questions SET _if_answered=0 WHERE id=?',[id]);q._if_answered=false;return q; });
  }
  submitAnswer(id: string,content: WrongQuestionContent,now: number=Date.now(),clearDetailDraft: boolean=true): Promise<WrongQuestionAttempt> {
    return this.access.serialized(() => this.access.transaction(async () => {
      validateWrongQuestionContent(content);if(await this.findQuestion(id)===undefined)throw new Error('错题不存在');
      const attempt: WrongQuestionAttempt = {id:wrongId('a-'),questionId:id,content,submittedAt:now,correct:null};
      await this.db.execute('INSERT INTO wrong_attempts VALUES(?,?,?,?,NULL)',[attempt.id,id,JSON.stringify(content),now]);


      if(clearDetailDraft){
        await this.queueStoredDraftImages(id);
        await this.db.execute('DELETE FROM wrong_answer_drafts WHERE question_id=?',[id]);
      }
      await this.db.execute('UPDATE wrong_questions SET last_answered_at=?,_if_answered=1 WHERE id=?',[now,id]);return attempt;
    }));
  }
  gradeAnswer(id: string,correct: boolean,now: number=Date.now()): Promise<WrongQuestion> {
    return this.access.serialized(() => this.access.transaction(async () => {
      const rows: StudyRow[] = await this.db.query('SELECT * FROM wrong_attempts WHERE id=?',[id]);


      if(!rows.length)throw new Error('回答不存在');if(rows[0]['correct']!==null)throw new Error('本次回答已批改');
      const q: WrongQuestion|undefined = await this.findQuestion(rows[0]['question_id'] as string);if(q===undefined)throw new Error('错题不存在');
      const r: WrongQuestionReviewState = scheduleWrongQuestionReview(q.review,correct,now);
      await this.db.execute('UPDATE wrong_attempts SET correct=? WHERE id=?',[correct?1:0,id]);


      if(!correct)await this.db.execute('INSERT OR REPLACE INTO wrong_latest_wrong VALUES(?,?)',[q.id,id]);
      await this.db.execute('UPDATE wrong_questions SET last_wrong_at=?,ease=?,repetitions=?,interval_days=?,due_at=?,wrong_count=?,last_graded_at=? WHERE id=?',
        [correct?q.lastWrongAt:now,r.ease,r.repetitions,r.intervalDays,r.dueAt,r.wrongCount,r.lastGradedAt,q.id]);
      q.lastWrongAt=correct?q.lastWrongAt:now;q.review=r;return q;
    }));
  }
  listCleanup(): Promise<string[]> { return this.access.serialized(async () => (await this.db.query('SELECT path FROM wrong_image_cleanup',[])).map((r: StudyRow): string => r['path'] as string)); }
  cleanImages(remove: (path: string) => Promise<void>): Promise<number> {

    return this.access.serialized(async()=>{
      const pending: StudyRow[]=await this.db.query('SELECT path FROM wrong_image_cleanup',[]);
      const rows: StudyRow[]=await this.db.query('SELECT content FROM wrong_questions UNION ALL SELECT content FROM wrong_attempts UNION ALL SELECT content FROM wrong_answer_drafts UNION ALL SELECT content FROM wrong_initial_answers',[]);
      const referenced: string[]=[];
      for(const row of rows){const content: WrongQuestionContent=JSON.parse(row['content'] as string) as WrongQuestionContent;referenced.push(...content.images);}
      const answers: StudyRow[]=await this.db.query('SELECT answer_images FROM wrong_questions',[]);
      for(const row of answers)referenced.push(...JSON.parse(row['answer_images'] as string) as string[]);
      let failures: number=0;
      for(const row of pending){const path: string=row['path'] as string;
        try{if(!referenced.includes(path))await remove(path);await this.db.execute('DELETE FROM wrong_image_cleanup WHERE path=?',[path]);}
        catch{failures+=1;}
      }
      return failures;
    });
  }
  queueCleanup(paths: string[]): Promise<void> {
    return this.access.serialized(() => this.access.transaction(async () => {
      for(const path of paths)await this.db.execute('INSERT OR IGNORE INTO wrong_image_cleanup VALUES(?)',[path]);
    }));
  }
  ackCleanup(path: string): Promise<void> { return this.access.serialized(() => this.db.execute('DELETE FROM wrong_image_cleanup WHERE path=?',[path])); }
}
