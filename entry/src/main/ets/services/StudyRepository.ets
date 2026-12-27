import { StudyDatabaseAccess } from './StudyDatabaseAccess';
import { CourseScheduleStore } from './CourseScheduleStore';
import { DemoMessage, DemoTask } from '../models/StudyModels';
import { StudyConversation, StudyDatabase, StudyRow, StudySession } from '../models/StudyPersistenceModels';
import { CourseImportDraft, CourseSchedule, CourseTimetable } from '../models/CourseImportModels';
import { createDefaultCourseTimetable } from './CourseTimetableService';
import { CourseImportCommit } from '../models/CourseAgentModels';
import { WrongQuestionStore, initializeWrongQuestionTables } from './WrongQuestionStore';
import { LearningMistake, parseLearningMistakes, validateLearningEvidence } from '../models/LearningNotebookModels';

const SESSION_SELECT: string = 'SELECT s.*, (SELECT COUNT(*) FROM messages m ' +
  "WHERE m.session_id = s.id) AS message_count, EXISTS(SELECT 1 FROM app_state a WHERE a.key = 'tutoring:' || s.id) AS tutoring, " +
  "(SELECT value FROM app_state WHERE key = 'chat-mode:' || s.id) AS chat_mode FROM sessions s";
const REUSABLE_SESSION_FILTER: string = "s.mode=? AND (?='demo' OR s.model=?) AND s.task_stage=0 AND s.pending_task=0 " +
  "AND NOT EXISTS(SELECT 1 FROM messages m WHERE m.session_id=s.id AND m.role='user')";

interface ChatModeGroup { id: string; legacyPartner: string; }

function sessionFromRow(row: StudyRow): StudySession {
  return {
    tutoring: row['tutoring'] === 1,
    chatMode: row['tutoring'] === 1 ? (row['chat_mode'] === 'exam' ? 'exam' : 'deep') : 'regular',
    id: row['id'] as string,
    title: row['title'] as string,
    mode: row['mode'] as string,
    model: row['model'] as string,
    createdAt: row['created_at'] as number,
    updatedAt: row['updated_at'] as number,
    taskStage: row['task_stage'] as number,
    pendingTask: row['pending_task'] === 1,
    messageCount: row['message_count'] as number
  };
}

function messageFromRow(row: StudyRow): DemoMessage {
  return {
    id: row['id'] as number,
    role: row['role'] as string,
    text: row['text'] as string,
    createdAt: row['created_at'] as number,
    status: row['status'] as string
  };
}


export class StudyRepository {
  private database: StudyDatabase;
  private access: StudyDatabaseAccess;
  private courses: CourseScheduleStore;

  constructor(database: StudyDatabase) {
    this.database = database;
    this.access = new StudyDatabaseAccess(database);
    this.courses = new CourseScheduleStore(database, this.access);
  }


  private serialized<T>(operation: () => Promise<T>): Promise<T> {
    return this.access.serialized(operation);
  }

  private transaction<T>(operation: () => Promise<T>): Promise<T> {
    return this.access.transaction(operation);
  }

  initialize(seed: DemoTask[]): Promise<void> {
    return this.serialized(async () => {
      const versions: StudyRow[] = await this.database.query('PRAGMA user_version', []);
      const version: number = versions[0]['user_version'] as number;


      if (version > 8) {

        throw new Error('Database version is newer than this application');
      }
      await this.transaction(async () => {
        await this.database.execute('CREATE TABLE IF NOT EXISTS sessions (' +
          'id TEXT PRIMARY KEY, title TEXT NOT NULL, mode TEXT NOT NULL, model TEXT NOT NULL, ' +
          'created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, ' +
          'task_stage INTEGER NOT NULL DEFAULT 0, pending_task INTEGER NOT NULL DEFAULT 0)', []);
        await this.database.execute('CREATE TABLE IF NOT EXISTS messages (' +
          'session_id TEXT NOT NULL, id INTEGER NOT NULL, role TEXT NOT NULL, text TEXT NOT NULL, ' +
          'created_at INTEGER NOT NULL, status TEXT NOT NULL, PRIMARY KEY (session_id, id))', []);
        await this.database.execute('CREATE TABLE IF NOT EXISTS tasks (' +
          'id TEXT PRIMARY KEY, title TEXT NOT NULL, course TEXT NOT NULL, deadline TEXT NOT NULL, ' +
          'done INTEGER NOT NULL, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL)', []);
        await this.database.execute('CREATE TABLE IF NOT EXISTS app_state (' +
          'key TEXT PRIMARY KEY, value TEXT NOT NULL)', []);
        await this.database.execute('CREATE INDEX IF NOT EXISTS sessions_recent ON sessions(updated_at DESC)', []);


        if (version < 5) {
          await this.database.execute("ALTER TABLE tasks ADD COLUMN status TEXT NOT NULL DEFAULT 'pending' CHECK(status IN ('pending','awaiting_review','completed'))", []);
          await this.database.execute("UPDATE tasks SET status = CASE WHEN done = 1 THEN 'completed' ELSE 'pending' END", []);
          await this.database.execute("ALTER TABLE tasks ADD COLUMN published TEXT NOT NULL DEFAULT ''", []);
          await this.database.execute('ALTER TABLE tasks ADD COLUMN score REAL', []);
          await this.database.execute("ALTER TABLE tasks ADD COLUMN source TEXT NOT NULL DEFAULT ''", []);
          await this.database.execute('ALTER TABLE tasks ADD COLUMN last_synced_at INTEGER', []);
        }
        await this.database.execute('CREATE TABLE IF NOT EXISTS homework_bindings (account_ref TEXT NOT NULL, term TEXT NOT NULL, course TEXT NOT NULL, remote_key TEXT NOT NULL, PRIMARY KEY(account_ref,term,course))', []);
        await this.database.execute('CREATE TABLE IF NOT EXISTS homework_receipts (id TEXT PRIMARY KEY, created_at INTEGER NOT NULL)', []);
        await this.database.execute("CREATE TRIGGER IF NOT EXISTS homework_score_insert BEFORE INSERT ON tasks WHEN NEW.score IS NOT NULL AND (NEW.status <> 'completed' OR NEW.score < 0) BEGIN SELECT RAISE(ABORT,'Invalid homework score'); END", []);
        await this.database.execute("CREATE TRIGGER IF NOT EXISTS homework_score_update BEFORE UPDATE ON tasks WHEN NEW.score IS NOT NULL AND (NEW.status <> 'completed' OR NEW.score < 0) BEGIN SELECT RAISE(ABORT,'Invalid homework score'); END", []);


        if (version === 0) {

          for (const task of seed) {
            await this.insertTask(task);
          }
        }
        await this.database.execute("UPDATE tasks SET status='awaiting_review',done=0 WHERE source='' AND status='completed' AND score IS NULL",[]);
        await this.database.execute('CREATE TABLE IF NOT EXISTS current_schedule (' +
          'id INTEGER PRIMARY KEY CHECK (id = 1), import_id TEXT NOT NULL, system TEXT NOT NULL, ' +
          'origin TEXT NOT NULL, academic_term TEXT NOT NULL, start_date TEXT NOT NULL, imported_at INTEGER NOT NULL)', []);
        await this.database.execute('CREATE TABLE IF NOT EXISTS schedule_entries (' +
          'id TEXT PRIMARY KEY, title TEXT NOT NULL, teacher TEXT NOT NULL, location TEXT NOT NULL, ' +
          'weekday INTEGER NOT NULL, start_section INTEGER NOT NULL, end_section INTEGER NOT NULL, ' +
          'weeks TEXT NOT NULL, weeks_text TEXT NOT NULL, start_time TEXT NOT NULL, end_time TEXT NOT NULL)', []);
        await this.database.execute('CREATE TABLE IF NOT EXISTS course_import_actions (' +
          'id TEXT PRIMARY KEY, session_id TEXT NOT NULL, message_id INTEGER NOT NULL, ' +
          'call_id TEXT NOT NULL, state TEXT NOT NULL, result TEXT NOT NULL)', []);
        await this.database.execute('CREATE TABLE IF NOT EXISTS course_import_receipts (' +
          'id TEXT PRIMARY KEY, import_id TEXT NOT NULL, digest TEXT NOT NULL, count INTEGER NOT NULL, created_at INTEGER NOT NULL)', []);
        await this.database.execute("UPDATE course_import_actions SET state = 'interrupted', result = '任务已中断，请重新发起导入' " +
          "WHERE state IN ('pending', 'browsing')", []);
        await this.database.execute('CREATE TABLE IF NOT EXISTS course_timetable (' +
          'id INTEGER PRIMARY KEY CHECK (id = 1), name TEXT NOT NULL, fixed_duration INTEGER NOT NULL, duration INTEGER NOT NULL)', []);
        await this.database.execute('CREATE TABLE IF NOT EXISTS course_period_times (' +
          'section INTEGER PRIMARY KEY, start_time TEXT NOT NULL, end_time TEXT NOT NULL)', []);


        if (version < 4) await this.writeTimetableData(createDefaultCourseTimetable());
        await initializeWrongQuestionTables(this.database);
        await this.database.execute('PRAGMA user_version = 8', []);

        await this.database.execute("UPDATE messages SET status = 'interrupted' WHERE status = 'pending'", []);
      });
    });
  }

  listSessions(): Promise<StudySession[]> {
    return this.serialized(async () => {
      const rows: StudyRow[] = await this.database.query(SESSION_SELECT + ' ORDER BY s.updated_at DESC, s.id DESC', []);
      return rows.map((row: StudyRow): StudySession => sessionFromRow(row));
    });
  }

  wrongQuestions(): WrongQuestionStore { return new WrongQuestionStore(this.database,this.access); }

  readSchedule(): Promise<CourseSchedule | undefined> {
    return this.courses.readSchedule();
  }

  readCourseTimetable(): Promise<CourseTimetable> {
    return this.courses.readCourseTimetable();
  }

  saveCourseTimetable(value: CourseTimetable): Promise<CourseTimetable> {
    return this.courses.saveCourseTimetable(value);
  }

  private async writeTimetableData(value: CourseTimetable): Promise<void> {
    return this.courses.writeTimetableData(value);
  }

  replaceSchedule(draft: CourseImportDraft, startDate: string,
    commit?: CourseImportCommit): Promise<CourseSchedule> {
    return this.courses.replaceSchedule(draft, startDate, commit);
  }

  clearSchedule(): Promise<void> {
    return this.courses.clearSchedule();
  }

  readCourseImportReceipt(id: string): Promise<string> {
    return this.courses.readCourseImportReceipt(id);
  }

  prepareCourseImportCommit(id: string): Promise<void> {
    return this.courses.prepareCourseImportCommit(id);
  }

  readPendingCourseImportCommit(): Promise<string> {
    return this.courses.readPendingCourseImportCommit();
  }

  acknowledgeCourseImportCommit(id: string): Promise<void> {
    return this.courses.acknowledgeCourseImportCommit(id);
  }

  updateCourseImportAction(id: string, state: string, result: string): Promise<boolean> {
    return this.courses.updateCourseImportAction(id, state, result);
  }

  recordCourseImportProgress(id: string, result: string): Promise<void> {
    return this.courses.recordCourseImportProgress(id, result);
  }

  getActiveSessionId(): Promise<string> {
    return this.serialized(async () => {
      const rows: StudyRow[] = await this.database.query("SELECT value FROM app_state WHERE key = 'active_session'", []);
      return rows.length === 0 ? '' : rows[0]['value'] as string;
    });
  }

  readReusableStartupSession(mode: string, model: string): Promise<StudyConversation | undefined> {
    return this.serialized(() => this.transaction(async () => {


      const rows: StudyRow[] = await this.database.query(
        "SELECT s.id FROM sessions s LEFT JOIN app_state a ON a.key='active_session' AND a.value=s.id " +
        'WHERE ' + REUSABLE_SESSION_FILTER + ' ' +
        "ORDER BY CASE WHEN a.value IS NOT NULL THEN 0 ELSE 1 END, s.updated_at DESC, s.created_at DESC, s.id DESC LIMIT 1",
        [mode,mode,model]);


      if (rows.length !== 1) return undefined;
      const conversation: StudyConversation = await this.readConversation(rows[0]['id'] as string);
      await this.setActive(conversation.session.id);
      return conversation;
    }));
  }

  refreshNewSessionTime(id: string, mode: string, model: string): Promise<boolean> {
    return this.serialized(() => this.transaction(async () => {
      const rows: StudyRow[] = await this.database.query(
        "SELECT s.id FROM sessions s WHERE s.id=? AND s.title='新对话' AND " + REUSABLE_SESSION_FILTER,
        [id, mode, mode, model]);
      if (rows.length !== 1) return false;
      await this.database.execute('UPDATE sessions SET updated_at=? WHERE id=?', [Date.now(), id]);
      return true;
    }));
  }

  readTutoringState(id: string): Promise<string | undefined> {
    return this.serialized(async () => {
      const rows: StudyRow[] = await this.database.query('SELECT value FROM app_state WHERE key = ?', ['tutoring:' + id]);
      return rows.length === 1 ? rows[0]['value'] as string : undefined;
    });
  }

  queryLearningNotebook(folderId: number, subject: string): Promise<string> {
    return this.wrongQuestions().learningContext(folderId, subject);
  }

  private async chatModeGroup(id: string): Promise<ChatModeGroup> {
    const groups: StudyRow[] = await this.database.query('SELECT value FROM app_state WHERE key = ?', ['chat-mode-group:' + id]);


    if (groups.length === 1) return { id: groups[0]['value'] as string, legacyPartner: '' };

    const rows: StudyRow[] = await this.database.query(
      "SELECT p.value FROM app_state p JOIN app_state r ON r.key = 'chat-mode-partner:' || p.value AND r.value = ? WHERE p.key = ?",
      [id, 'chat-mode-partner:' + id]);
    const legacy: string = rows.length === 1 ? rows[0]['value'] as string : '';
    return { id: legacy ? [id, legacy].sort()[0] : id, legacyPartner: legacy };
  }

  readChatModePartner(id: string, targetMode: string = ''): Promise<string> {
    return this.serialized(async () => {
      const source: StudyRow[] = await this.database.query(SESSION_SELECT + ' WHERE s.id = ?', [id]);


      if (source.length !== 1) return '';
      const current: StudySession = sessionFromRow(source[0]);
      const wanted: string = targetMode || (current.tutoring ? 'regular' : 'deep');
      const group: ChatModeGroup = await this.chatModeGroup(id);
      const rows: StudyRow[] = await this.database.query(SESSION_SELECT +
        " WHERE s.id = ? OR EXISTS(SELECT 1 FROM app_state g WHERE g.key = 'chat-mode-group:' || s.id AND g.value = ?)",
        [group.legacyPartner, group.id]);
      const selected: StudySession | undefined = rows.map((row: StudyRow): StudySession => sessionFromRow(row)).find(
        (session: StudySession): boolean => session.id !== id && session.chatMode === wanted && session.mode === current.mode &&
          (current.mode !== 'cloud' || session.model === current.model));
      return selected?.id || '';
    });
  }

  createSession(mode: string, model: string, welcome: DemoMessage[], tutoring: boolean = false,
    partnerId: string = '', learningMode: string = 'deep'): Promise<StudyConversation> {
    return this.serialized(() => this.transaction(async () => {
      const chatMode: string = tutoring ? (learningMode === 'exam' ? 'exam' : 'deep') : 'regular';
      let group: ChatModeGroup = { id: '', legacyPartner: '' };


      if (partnerId) {
        const rows: StudyRow[] = await this.database.query(SESSION_SELECT + ' WHERE s.id = ?', [partnerId]);


        if (rows.length !== 1) throw new Error('Chat mode source no longer exists');
        const partner: StudySession = sessionFromRow(rows[0]);


        if (partner.mode !== mode || (mode === 'cloud' && partner.model !== model) ||
          partner.chatMode === chatMode) throw new Error('Incompatible chat mode source');
        group = await this.chatModeGroup(partnerId);
      }
      const now: number = Date.now();
      const id: string = 'session-' + now.toString() + '-' + Math.floor(Math.random() * 1000000000).toString();
      await this.database.execute('INSERT INTO sessions VALUES (?, ?, ?, ?, ?, ?, 0, 0)',
        [id, '新对话', mode, model, now, now]);
      const messages: DemoMessage[] = [];
      for (const message of welcome) {
        const stored: DemoMessage = {
          id: message.id,
          role: message.role,
          text: message.text,
          createdAt: message.createdAt === undefined ? now : message.createdAt,
          status: 'complete'
        };
        await this.insertMessage(id, stored, 'complete');
        messages.push(stored);
      }
      await this.setActive(id);


      if (tutoring) {
        await this.database.execute('INSERT INTO app_state VALUES (?, ?)', ['chat-mode:' + id, chatMode]);
        await this.database.execute('INSERT INTO app_state VALUES (?, ?)', ['tutoring:' + id,
          JSON.stringify({ topic: '', foundation: '', currentPoint: '', coveredPoints: [], reviewPoints: [], phase: 'clarifying', summary: '' })]);
      }

      await this.database.execute('INSERT OR REPLACE INTO app_state VALUES (?, ?)', ['chat-mode-group:' + id, partnerId ? group.id : id]);


      if (partnerId) await this.database.execute('INSERT OR REPLACE INTO app_state VALUES (?, ?)', ['chat-mode-group:' + partnerId, group.id]);


      if (group.legacyPartner) await this.database.execute('INSERT OR REPLACE INTO app_state VALUES (?, ?)', ['chat-mode-group:' + group.legacyPartner, group.id]);
      // Native RDB can query on a separate read connection. Do not read an
      // uncommitted insert; return the exact data whose commit is awaited above.
      const session: StudySession = {
        tutoring: tutoring,
        chatMode: chatMode,
        id: id,
        title: '新对话',
        mode: mode,
        model: model,
        createdAt: now,
        updatedAt: now,
        taskStage: 0,
        pendingTask: false,
        messageCount: messages.length
      };
      const conversation: StudyConversation = { session: session, messages: messages };
      return conversation;
    }));
  }

  openSession(id: string): Promise<StudyConversation> {
    return this.serialized(() => this.transaction(async () => {
      const conversation: StudyConversation = await this.readConversation(id);
      await this.setActive(id);
      return conversation;
    }));
  }

  private async setActive(id: string): Promise<void> {
    await this.database.execute("INSERT OR REPLACE INTO app_state VALUES ('active_session', ?)", [id]);
  }

  private async readConversation(id: string): Promise<StudyConversation> {
    const rows: StudyRow[] = await this.database.query(SESSION_SELECT + ' WHERE s.id = ?', [id]);


    if (rows.length !== 1) {
      throw new Error('Conversation no longer exists');
    }
    return { session: sessionFromRow(rows[0]), messages: await this.readMessages(id, 0) };
  }

  private async readMessages(id: string, beforeId: number): Promise<DemoMessage[]> {
    const rows: StudyRow[] = beforeId === 0 ?
      await this.database.query('SELECT * FROM messages WHERE session_id = ? ORDER BY id DESC LIMIT 50', [id]) :
      await this.database.query('SELECT * FROM messages WHERE session_id = ? AND id < ? ORDER BY id DESC LIMIT 50',
        [id, beforeId]);
    const messages: DemoMessage[] = rows.reverse().map((row: StudyRow): DemoMessage => messageFromRow(row));
    const actions: StudyRow[] = await this.database.query('SELECT * FROM course_import_actions WHERE session_id = ?', [id]);
    for (const message of messages) {
      const action: StudyRow | undefined = actions.find((row: StudyRow): boolean => row['message_id'] === message.id);


      if (action !== undefined) {
        message.importActionId = action['id'] as string;
        message.importActionState = action['state'] as string;
        message.importCallId = action['call_id'] as string;


        if ((action['result'] as string).length > 0) message.text = action['result'] as string;
      }
    }
    return messages;
  }

  loadOlderMessages(id: string, beforeId: number): Promise<DemoMessage[]> {
    return this.serialized(() => this.readMessages(id, beforeId));
  }

  appendUserMessage(id: string, message: DemoMessage): Promise<void> {
    return this.serialized(() => this.transaction(async () => {
      await this.readConversation(id);
      await this.insertMessage(id, message, 'pending');
      const title: string = message.text.trim().replace(/\s+/g, ' ').slice(0, 24);
      await this.database.execute("UPDATE sessions SET title = CASE WHEN title = '新对话' THEN ? ELSE title END, " +
        'updated_at = ? WHERE id = ?', [title, Date.now(), id]);
    }));
  }

  completeTurn(id: string, userId: number, reply: DemoMessage, success: boolean,
    taskStage: number, pendingTask: boolean, tutoringStateJson?: string, learningMistakesJson?: string): Promise<void> {
    return this.serialized(() => this.transaction(async () => {
      const users: StudyRow[] = await this.database.query(
        "SELECT id FROM messages WHERE session_id = ? AND id = ? AND role = 'user' AND status = 'pending'", [id, userId]);


      if (users.length !== 1) {
        throw new Error('Turn was cancelled or removed');
      }
      await this.insertMessage(id, reply, success ? 'complete' : 'failed');



      if (success && tutoringStateJson !== undefined) {
        const states: StudyRow[] = await this.database.query('SELECT value FROM app_state WHERE key = ?', ['tutoring:' + id]);


        if (states.length !== 1 || tutoringStateJson.length > 12000) throw new Error('Learning session is no longer valid');
        await this.database.execute('UPDATE app_state SET value = ? WHERE key = ?', [tutoringStateJson, 'tutoring:' + id]);
      }


      if (success && learningMistakesJson !== undefined) {


        if (tutoringStateJson === undefined) throw new Error('Only a learning turn may save notebook questions');
        const items: LearningMistake[] = parseLearningMistakes(learningMistakesJson);
        const evidence: StudyRow[] = await this.database.query('SELECT role,text,id FROM messages WHERE session_id=? AND id<=? ORDER BY id DESC LIMIT 50', [id,userId]);
        const current: StudyRow | undefined = evidence.find((row: StudyRow): boolean => row['id'] === userId && row['role'] === 'user');


        if (current === undefined) throw new Error('Learning response evidence is missing');
        const questions: string[] = evidence.filter((row: StudyRow): boolean => row['role'] === 'assistant').map((row: StudyRow): string => row['text'] as string);
        questions.push(current['text'] as string);
        for (const item of items) validateLearningEvidence(item, current['text'] as string, questions);
        await this.wrongQuestions().saveLearningMistakesInTransaction(id,userId,items);
      }


      if (reply.importActionId !== undefined && reply.importActionId.length > 0 && success) {
        await this.database.execute('INSERT INTO course_import_actions VALUES (?, ?, ?, ?, ?, ?)',
          [reply.importActionId, id, reply.id, reply.importCallId || reply.importActionId, 'pending', '']);
      }
      await this.database.execute('UPDATE messages SET status = ? WHERE session_id = ? AND id = ?',
        [success ? 'answered' : 'failed', id, userId]);
      await this.database.execute('UPDATE sessions SET updated_at = ?, task_stage = ?, pending_task = ? WHERE id = ?',
        [Date.now(), taskStage, pendingTask ? 1 : 0, id]);
    }));
  }

  interruptTurn(id: string): Promise<void> {
    return this.serialized(() => this.database.execute(
      "UPDATE messages SET status = 'interrupted' WHERE session_id = ? AND status = 'pending'", [id]));
  }

  private async insertMessage(id: string, message: DemoMessage, status: string): Promise<void> {
    await this.database.execute('INSERT INTO messages VALUES (?, ?, ?, ?, ?, ?)',
      [id, message.id, message.role, message.text, message.createdAt === undefined ? Date.now() : message.createdAt, status]);
  }

  deleteSession(id: string): Promise<void> {
    return this.serialized(() => this.transaction(async () => {
      await this.database.execute('DELETE FROM messages WHERE session_id = ?', [id]);
      await this.database.execute('DELETE FROM course_import_actions WHERE session_id = ?', [id]);
      await this.database.execute('DELETE FROM sessions WHERE id = ?', [id]);
      await this.database.execute('DELETE FROM app_state WHERE key = ?', ['tutoring:' + id]);
      await this.database.execute('DELETE FROM app_state WHERE key IN (?, ?)', ['chat-mode:' + id, 'chat-mode-group:' + id]);
      await this.database.execute("DELETE FROM app_state WHERE key = ? OR (key LIKE 'chat-mode-partner:%' AND value = ?)",
        ['chat-mode-partner:' + id, id]);
      await this.database.execute("DELETE FROM app_state WHERE key = 'active_session' AND value = ?", [id]);
    }));
  }

  listTasks(): Promise<DemoTask[]> {
    return this.serialized(async () => {
      const rows: StudyRow[] = await this.database.query('SELECT * FROM tasks ORDER BY created_at, id', []);
      return rows.map((row: StudyRow): DemoTask => {
        return {
          id: row['id'] as string,
          title: row['title'] as string,
          course: row['course'] as string,
          deadline: row['deadline'] as string,
          done: row['status'] === 'completed',
          status: row['status'] as string,
          published: row['published'] as string,
          score: typeof row['score'] === 'number' ? row['score'] as number : undefined,
          source: row['source'] as string,
          lastSyncedAt: typeof row['last_synced_at'] === 'number' ? row['last_synced_at'] as number : undefined
        };
      });
    });
  }

  private validateTask(task: DemoTask): void {


    if (task.id.length === 0 || task.title.trim().length === 0 || task.title.length > 60 ||
      task.course.length > 60 || task.deadline.length > 80) {
      throw new Error('Invalid task fields');
    }


    if (task.status && !['pending','awaiting_review','completed'].includes(task.status)) throw new Error('Invalid task state');


    if (task.score !== undefined && (!Number.isFinite(task.score) || task.score < 0)) throw new Error('Invalid score');
  }

  private async insertTask(task: DemoTask): Promise<void> {
    this.validateTask(task);
    const now: number = Date.now();
    let status: string = task.status || (task.done ? 'completed' : 'pending');


    if (!task.source && status==='completed' && task.score===undefined) status='awaiting_review';


    if (!task.source && status==='awaiting_review' && task.score!==undefined) status='completed';
    await this.database.execute('INSERT INTO tasks (id,title,course,deadline,done,created_at,updated_at,status,published,score,source,last_synced_at) VALUES (?,?,?,?,?,?,?,?,?,?,?,?)',
      [task.id, task.title.trim(), task.course, task.deadline, status === 'completed' ? 1 : 0, now, now,
        status, task.published || '', status === 'completed' ? task.score ?? null : null, task.source || '', task.lastSyncedAt ?? null]);
  }

  addTask(task: DemoTask): Promise<void> {
    return this.serialized(() => this.insertTask(task));
  }

  updateTask(task: DemoTask): Promise<void> {
    return this.serialized(async () => {
      this.validateTask(task);
      const existing: StudyRow[] = await this.database.query('SELECT * FROM tasks WHERE id = ?', [task.id]);


      if (existing.length !== 1) {
        throw new Error('Task no longer exists');
      }


      if ((existing[0]['source'] as string).length > 0) {
        throw new Error('Imported homework is read-only');
      } else {
        let status: string = task.status || (task.done ? 'completed' : 'pending');


        if (existing[0]['status']!=='pending' && status==='pending') throw new Error('Completed confirmation cannot be undone');


        if (typeof existing[0]['score']==='number' && task.score===undefined) throw new Error('An existing score cannot be empty');


        if (status==='completed' && task.score===undefined) status='awaiting_review';


        if (status==='awaiting_review' && task.score!==undefined) status='completed';
        await this.database.execute('UPDATE tasks SET title=?,course=?,deadline=?,done=?,status=?,published=?,score=?,updated_at=? WHERE id=?',
          [task.title.trim(),task.course,task.deadline,status === 'completed' ? 1 : 0,status,task.published || '',
            status === 'completed' ? task.score ?? null : null,Date.now(),task.id]);
      }
    });
  }

  deleteTask(id: string): Promise<void> {
    return this.serialized(() => this.database.execute('DELETE FROM tasks WHERE id = ?', [id]));
  }

  deleteAllTasks(): Promise<void> {
    return this.serialized(() => this.transaction(async () => {
      await this.database.execute('DELETE FROM tasks',[]);
      await this.database.execute("DELETE FROM app_state WHERE key LIKE 'homework-agent:%'",[]);
    }));
  }

  confirmManualTaskDone(id: string): Promise<void> {
    return this.serialized(async () => {
      const rows: StudyRow[] = await this.database.query('SELECT source,status FROM tasks WHERE id=?',[id]);


      if (rows.length!==1 || rows[0]['source']!=='' || rows[0]['status']!=='pending') throw new Error('Manual task is not pending');
      await this.database.execute("UPDATE tasks SET status='awaiting_review',done=0,score=NULL,updated_at=? WHERE id=?",[Date.now(),id]);
    });
  }

  gradeManualTask(id: string,score: number): Promise<void> {
    return this.serialized(async () => {


      if (!Number.isFinite(score) || score<0) throw new Error('Invalid score');
      const rows: StudyRow[] = await this.database.query('SELECT source,status FROM tasks WHERE id=?',[id]);


      if (rows.length!==1 || rows[0]['source']!=='' || rows[0]['status']==='pending') throw new Error('Task cannot be graded');
      await this.database.execute("UPDATE tasks SET status='completed',done=1,score=?,updated_at=? WHERE id=?",[score,Date.now(),id]);
    });
  }

  readHomeworkAgentState(account: string,importId: string): Promise<string> {
    return this.serialized(async () => {
      const rows: StudyRow[] = await this.database.query('SELECT value FROM app_state WHERE key=?',['homework-agent:'+account+':'+importId]);
      return rows.length ? rows[0]['value'] as string : '';
    });
  }

  saveHomeworkAgentState(account: string,importId: string,state: string): Promise<void> {
    return this.serialized(() => this.transaction(async () => {
      const rows: StudyRow[] = await this.database.query('SELECT import_id FROM current_schedule WHERE id=1',[]);


      if (rows.length!==1 || rows[0]['import_id']!==importId) throw new Error('Schedule changed');
      await this.database.execute('INSERT OR REPLACE INTO app_state(key,value) VALUES(?,?)',['homework-agent:'+account+':'+importId,state]);
    }));
  }

  readHomeworkBinding(account: string, term: string, course: string): Promise<string> {
    return this.serialized(async () => {
      const rows: StudyRow[] = await this.database.query('SELECT remote_key FROM homework_bindings WHERE account_ref=? AND term=? AND course=?',[account,term,course]);
      return rows.length ? rows[0]['remote_key'] as string : '';
    });
  }

  updateHomeworkReply(sessionId: string, userId: number, text: string): Promise<void> {
    return this.serialized(() => this.transaction(async () => {
      const replies: StudyRow[] = await this.database.query("SELECT a.id FROM messages a JOIN messages u ON a.session_id=u.session_id AND u.id=? AND u.role='user' WHERE a.session_id=? AND a.id=? AND a.role='assistant'",[userId,sessionId,userId+1]);


      if (replies.length !== 1) throw new Error('Sync reply no longer exists');
      await this.database.execute("UPDATE messages SET text=?,status='complete' WHERE session_id=? AND id=?",[text,sessionId,userId+1]);
      await this.database.execute('UPDATE sessions SET updated_at=? WHERE id=?',[Date.now(),sessionId]);
    }));
  }

  saveHomeworkCourse(account: string, term: string, course: string, remoteKey: string,
    importId: string, receipt: string, tasks: DemoTask[]): Promise<void> {
    return this.serialized(() => this.transaction(async () => {
      const schedules: StudyRow[] = await this.database.query('SELECT import_id FROM current_schedule WHERE id=1',[]);


      if (schedules.length !== 1 || schedules[0]['import_id'] !== importId) throw new Error('Schedule changed');
      const prior: StudyRow[] = await this.database.query('SELECT id FROM homework_receipts WHERE id=?',[receipt]);


      if (prior.length) return;
      for (const task of tasks) {
        this.validateTask(task);


        if (task.course !== course || task.source !== account + ':' + remoteKey ||
          !task.id.startsWith('cx:' + account + ':' + remoteKey + ':') ||
          !['pending','awaiting_review','completed'].includes(task.status || '') ||
          (task.status === 'completed' && (task.score === undefined || !Number.isFinite(task.score)))) throw new Error('Invalid homework batch');
        const priorTask: StudyRow[] = await this.database.query('SELECT created_at FROM tasks WHERE id=?',[task.id]);


        if (priorTask.length) {
          await this.database.execute('UPDATE tasks SET title=?,course=?,deadline=?,done=?,status=?,published=?,score=?,source=?,last_synced_at=?,updated_at=? WHERE id=?',
            [task.title,task.course,task.deadline,task.status === 'completed' ? 1 : 0,task.status || 'pending',task.published || '',task.score ?? null,task.source || '',task.lastSyncedAt ?? null,Date.now(),task.id]);
        } else await this.insertTask(task);
      }
      await this.database.execute('INSERT OR REPLACE INTO homework_bindings VALUES (?,?,?,?)',[account,term,course,remoteKey]);
      await this.database.execute('INSERT INTO homework_receipts VALUES (?,?)',[receipt,Date.now()]);
    }));
  }

  // The prototype confirmation and its task are one transaction: never duplicate after restart.
  confirmDemoTask(id: string, task: DemoTask, reply: DemoMessage): Promise<void> {
    return this.serialized(() => this.transaction(async () => {
      const conversation: StudyConversation = await this.readConversation(id);


      if (!conversation.session.pendingTask) {
        throw new Error('No pending task to confirm');
      }
      await this.insertTask(task);
      await this.insertMessage(id, reply, 'complete');
      await this.database.execute('UPDATE sessions SET task_stage = 0, pending_task = 0, updated_at = ? WHERE id = ?',
        [Date.now(), id]);
    }));
  }

  cancelDemoTask(id: string, reply: DemoMessage): Promise<void> {
    return this.serialized(() => this.transaction(async () => {
      const conversation: StudyConversation = await this.readConversation(id);


      if (!conversation.session.pendingTask) {
        throw new Error('No pending task to cancel');
      }
      await this.insertMessage(id, reply, 'complete');
      await this.database.execute('UPDATE sessions SET task_stage = 0, pending_task = 0, updated_at = ? WHERE id = ?',
        [Date.now(), id]);
    }));
  }

  restoreExampleTasks(seed: DemoTask[]): Promise<void> {
    return this.serialized(() => this.transaction(async () => {
      // Restoring examples does not remove personal tasks or saved conversations.
      for (const task of seed) {
        await this.database.execute('DELETE FROM tasks WHERE id = ?', [task.id]);
        await this.insertTask(task);
      }
    }));
  }
}
