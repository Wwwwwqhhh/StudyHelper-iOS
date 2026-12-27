import { StudyDatabase, StudyRow } from '../models/StudyPersistenceModels';
import { KnowledgeCourse, KnowledgeDocument, KnowledgeImportInput, KnowledgePage, KnowledgeChunk, KnowledgeHit, KnowledgeFormat, KnowledgeSource, isKnowledgeVisual } from '../models/KnowledgeModels';
import { StudyDatabaseAccess } from './StudyDatabaseAccess';
import { KnowledgeSearchService, splitKnowledgeDocument } from './KnowledgeSearch';
import { CourseScheduleEntry } from '../models/CourseImportModels';

export const NETWORK_EXAMPLE_TITLE: string = 'TCP 基础（教学样例）';
const NETWORK_EXAMPLE_REMOVED: string = 'network-example-removed';
let knowledgeSequence: number = 0;
function knowledgeId(prefix: string): string {
  knowledgeSequence++;
  return prefix + Date.now().toString(36) + '-' + knowledgeSequence.toString(36) + '-' + Math.random().toString(36).slice(2, 10);
}
function knowledgeDocumentFromRow(row: StudyRow): KnowledgeDocument {
  return { id: row['document_id'] as string, revisionId: row['revision_id'] as string,
    courseId: row['course_id'] as string, courseName: row['course_name'] as string,
    title: row['title'] as string, format: row['format'] as KnowledgeFormat, source: row['source'] as KnowledgeSource,
    enabled: row['enabled'] === 1, text: row['text'] as string, pages: JSON.parse(row['pages'] as string) as KnowledgePage[],
    filePath: row['file_path'] as string, createdAt: row['created_at'] as number, updatedAt: row['updated_at'] as number };
}

export class KnowledgeStore {
  private database: StudyDatabase;
  private access: StudyDatabaseAccess;
  constructor(database: StudyDatabase, access?: StudyDatabaseAccess) {
    this.database = database;
    this.access = access || new StudyDatabaseAccess(database);
  }
  initialize(): Promise<void> {
    return this.access.serialized(async () => {
      await this.access.transaction(async () => {
        await this.database.execute('CREATE TABLE IF NOT EXISTS knowledge_documents (id TEXT PRIMARY KEY, current_revision TEXT NOT NULL, enabled INTEGER NOT NULL, created_at INTEGER NOT NULL)', []);
        await this.database.execute('CREATE TABLE IF NOT EXISTS knowledge_revisions (revision_id TEXT PRIMARY KEY, document_id TEXT NOT NULL, course_id TEXT NOT NULL, course_name TEXT NOT NULL, title TEXT NOT NULL, format TEXT NOT NULL, source TEXT NOT NULL, text TEXT NOT NULL, pages TEXT NOT NULL, file_path TEXT NOT NULL, updated_at INTEGER NOT NULL)', []);
        await this.database.execute('CREATE TABLE IF NOT EXISTS knowledge_chunks (id TEXT PRIMARY KEY, document_id TEXT NOT NULL, revision_id TEXT NOT NULL, heading TEXT NOT NULL, text TEXT NOT NULL, page INTEGER, position INTEGER NOT NULL)', []);
        await this.database.execute('CREATE TABLE IF NOT EXISTS knowledge_folders (id TEXT PRIMARY KEY, name TEXT NOT NULL)', []);
        await this.database.execute('CREATE TABLE IF NOT EXISTS knowledge_flags (key TEXT PRIMARY KEY NOT NULL)', []);
        await this.database.execute('CREATE INDEX IF NOT EXISTS knowledge_course ON knowledge_revisions(course_id)', []);
        await this.database.execute('CREATE INDEX IF NOT EXISTS knowledge_chunk_revision ON knowledge_chunks(revision_id)', []);
      });
      await this.access.transaction(async () => {
        const groups: Map<string, KnowledgeCourse[]> = new Map<string, KnowledgeCourse[]>();
        for (const course of await this.readCourses()) {
          const separator: number = course.name.lastIndexOf(' · ');
          const legacy: boolean = course.id.startsWith('schedule-') && !course.id.startsWith('schedule-course:"');
          const name: string = (legacy && separator >= 0 ? course.name.slice(0, separator) : course.name).trim();
          const group: KnowledgeCourse[] = groups.get(name) ?? [];
          group.push(course);
          groups.set(name, group);
        }
        for (const name of groups.keys()) {
          const courses: KnowledgeCourse[] = groups.get(name) ?? [];
          if (courses.length === 1 && courses[0].name === name) continue;
          const target: KnowledgeCourse = courses.find((course: KnowledgeCourse): boolean => course.name === name) ?? courses[0];
          await this.database.execute('INSERT OR REPLACE INTO knowledge_folders (id,name) VALUES (?,?)', [target.id, name]);
          for (const course of courses) {
            await this.database.execute('UPDATE knowledge_revisions SET course_id=?, course_name=? WHERE course_id=?',
              [target.id, name, course.id]);
            if (course.id !== target.id) await this.database.execute('DELETE FROM knowledge_folders WHERE id=?', [course.id]);
          }
        }
      });
    });
  }
  private async readDocuments(courseId?: string): Promise<KnowledgeDocument[]> {
    const rows: StudyRow[] = await this.database.query('SELECT r.*, d.enabled, d.created_at FROM knowledge_documents d JOIN knowledge_revisions r ON r.revision_id=d.current_revision' + (courseId !== undefined ? ' WHERE r.course_id=?' : '') + ' ORDER BY r.updated_at DESC, d.id', courseId !== undefined ? [courseId] : []);
    return rows.map(knowledgeDocumentFromRow);
  }
  listDocuments(courseId?: string): Promise<KnowledgeDocument[]> { return this.access.serialized(() => this.readDocuments(courseId)); }
  listCourses(): Promise<KnowledgeCourse[]> {
    return this.access.serialized(() => this.readCourses());
  }
  private async readCourses(): Promise<KnowledgeCourse[]> {
    const rows: StudyRow[] = await this.database.query(
      'WITH counts AS (SELECT r.course_id AS id, MIN(r.course_name) AS name, COUNT(*) AS documents, ' +
      'SUM(CASE WHEN d.enabled=1 THEN 1 ELSE 0 END) AS enabled FROM knowledge_documents d ' +
      'JOIN knowledge_revisions r ON r.revision_id=d.current_revision GROUP BY r.course_id) ' +
      'SELECT f.id, f.name, COALESCE(c.documents,0) AS documents, COALESCE(c.enabled,0) AS enabled ' +
      'FROM knowledge_folders f LEFT JOIN counts c ON c.id=f.id UNION ALL ' +
      'SELECT c.id, c.name, c.documents, c.enabled FROM counts c WHERE NOT EXISTS ' +
      '(SELECT 1 FROM knowledge_folders f WHERE f.id=c.id) ORDER BY enabled DESC, name, id', []);
    return rows.map((row: StudyRow): KnowledgeCourse => ({ id: row['id'] as string, name: row['name'] as string,
      documentCount: row['documents'] as number, enabledCount: row['enabled'] as number }));
  }
  syncScheduleCourses(entries: CourseScheduleEntry[], createMissing: boolean): Promise<number> {
    const candidates: Set<string> = new Set<string>();
    for (const entry of entries) {
      const title: string = entry.title.trim();
      if (title) candidates.add(title);
    }
    const folders: string[] = Array.from(candidates);
    const network: string | undefined = folders.find((title: string): boolean =>
      title.replace(/\s/g, '').replace(/[（(][^）)]*[）)]$/, '') === '计算机网络');
    if (folders.length === 0 || (!createMissing && network === undefined)) return Promise.resolve(0);
    return this.access.serialized(() => this.access.transaction(async () => {
      const existing: KnowledgeCourse[] = await this.readCourses();
      const sample: StudyRow[] = network === undefined ? [] : await this.database.query(
        "SELECT r.course_id FROM knowledge_revisions r JOIN knowledge_documents d ON d.current_revision=r.revision_id " +
        "WHERE r.source='builtin' AND r.title=? LIMIT 1", [NETWORK_EXAMPLE_TITLE]);
      let added: number = 0;
      for (const name of folders) {
        const moveSample: boolean = name === network && sample.length > 0;
        if (!createMissing && !moveSample) continue;
        const match: KnowledgeCourse | undefined = existing.find((course: KnowledgeCourse): boolean => course.name === name);
        const id: string = match?.id ?? 'schedule-course:' + JSON.stringify(name);
        await this.database.execute('INSERT OR IGNORE INTO knowledge_folders (id,name) VALUES (?,?)', [id, name]);
        if (match === undefined) added++;
        if (moveSample && sample[0]['course_id'] !== id) {

          await this.database.execute("UPDATE knowledge_revisions SET course_id=?, course_name=? WHERE source='builtin' AND title=?",
            [id, name, NETWORK_EXAMPLE_TITLE]);
        }
      }
      return added;
    }));
  }
  hasNetworkExampleOrRemoval(): Promise<boolean> {
    return this.access.serialized(async () => {
      const rows: StudyRow[] = await this.database.query(
        "SELECT 1 FROM knowledge_flags WHERE key=? UNION ALL SELECT 1 FROM knowledge_revisions WHERE source='builtin' AND title=? LIMIT 1",
        [NETWORK_EXAMPLE_REMOVED, NETWORK_EXAMPLE_TITLE]);
      return rows.length > 0;
    });
  }
  getDocument(id: string, revision?: string): Promise<KnowledgeDocument | undefined> {
    return this.access.serialized(async () => {
      const rows: StudyRow[] = await this.database.query('SELECT r.*, d.enabled, d.created_at FROM knowledge_documents d JOIN knowledge_revisions r ON r.document_id=d.id WHERE d.id=? AND r.revision_id=' + (revision !== undefined ? '?' : 'd.current_revision'), revision !== undefined ? [id, revision] : [id]);
      return rows.length ? knowledgeDocumentFromRow(rows[0]) : undefined;
    });
  }
  async importDocument(input: KnowledgeImportInput, cancelled?: () => boolean): Promise<KnowledgeDocument> {
    const check = (): void => { if (cancelled && cancelled()) throw new Error('导入已取消'); };
    check();


    if (!input.courseId.trim() || !input.courseName.trim() || !input.title.trim()) throw new Error('课程和资料标题不能为空');


    const visual: boolean = isKnowledgeVisual(input.format);
    const hasText: boolean = input.text.trim().length > 0;
    if ((!visual && !['md','markdown','txt'].includes(input.format)) || !['builtin','personal'].includes(input.source)) throw new Error('不支持的资料格式或来源');
    if (!hasText && (!visual || !input.filePath)) throw new Error('正文为空，无法导入');
    const pages: KnowledgePage[] = (input.pages || []).map((page: KnowledgePage): KnowledgePage => ({ page: page.page, text: page.text }));
    let previousPage: number = 0;
    for (const page of pages) {
      if (!Number.isInteger(page.page) || page.page <= previousPage || (!visual && !page.text.trim())) throw new Error('资料页码或页面正文无效');
      previousPage = page.page;
    }
    const chunks: KnowledgeChunk[] = splitKnowledgeDocument(input.text, pages);
    check();
    // Capture values before entering the queue so caller mutation cannot publish mismatched chunks.
    const draft: KnowledgeImportInput = { courseId: input.courseId, courseName: input.courseName,
      title: input.title, format: input.format, source: input.source, text: input.text,
      pages: pages, filePath: input.filePath, replaceId: input.replaceId };
    return this.access.serialized(async () => {
      check();
      const documents: KnowledgeDocument[] = await this.readDocuments();
      const old: KnowledgeDocument | undefined = documents.find((item: KnowledgeDocument) => item.id === draft.replaceId);


      if (draft.replaceId && !old) throw new Error('待替换资料不存在');


      if (old && (old.courseId !== draft.courseId || old.source !== draft.source)) throw new Error('替换不能改变课程或资料来源');
      const canonical: string = draft.text.replace(/\r\n/g, '\n').trim();


      if (canonical && documents.some((item: KnowledgeDocument) => item.courseId === draft.courseId && item.text.replace(/\r\n/g, '\n').trim() === canonical)) throw new Error('该课程已存在相同内容的资料');
      const now: number = Date.now();
      const enabled: boolean = hasText && (old === undefined || old.enabled || !old.text.trim());
      const document: KnowledgeDocument = { id: old ? old.id : knowledgeId('kd-'), revisionId: knowledgeId('kr-'), courseId: draft.courseId, courseName: draft.courseName.trim(), title: draft.title.trim(), format: draft.format, source: draft.source, enabled: enabled, text: draft.text, pages: pages, filePath: draft.filePath || '', createdAt: old ? old.createdAt : now, updatedAt: now };
      await this.access.transaction(async () => {
        check();
        await this.database.execute('INSERT INTO knowledge_revisions (revision_id,document_id,course_id,course_name,title,format,source,text,pages,file_path,updated_at) VALUES (?,?,?,?,?,?,?,?,?,?,?)', [document.revisionId, document.id, document.courseId, document.courseName, document.title, document.format, document.source, document.text, JSON.stringify(document.pages), document.filePath, now]);
        for (const chunk of chunks) {
          check();
          await this.database.execute('INSERT INTO knowledge_chunks (id,document_id,revision_id,heading,text,page,position) VALUES (?,?,?,?,?,?,?)', [document.revisionId + ':' + chunk.index, document.id, document.revisionId, chunk.heading, chunk.text, chunk.page === undefined ? null : chunk.page, chunk.index]);
        }
        check();


        if (old) await this.database.execute('UPDATE knowledge_documents SET current_revision=?, enabled=? WHERE id=?', [document.revisionId, enabled ? 1 : 0, document.id]);
        else await this.database.execute('INSERT INTO knowledge_documents (id,current_revision,enabled,created_at) VALUES (?,?,?,?)', [document.id, document.revisionId, enabled ? 1 : 0, now]);
        check();
      });
      return document;
    });
  }
  setEnabled(id: string, enabled: boolean): Promise<void> {
    return this.access.serialized(() => this.database.execute('UPDATE knowledge_documents SET enabled=? WHERE id=? ' +
      'AND EXISTS(SELECT 1 FROM knowledge_chunks WHERE revision_id=knowledge_documents.current_revision)', [enabled ? 1 : 0, id]));
  }
  removeDocument(id: string): Promise<string[]> {
    return this.access.serialized(() => this.access.transaction(() => this.deleteDocuments([id])));
  }
  removeCourse(id: string): Promise<string[]> {
    return this.access.serialized(() => this.access.transaction(async () => {
      const rows: StudyRow[] = await this.database.query('SELECT d.id FROM knowledge_documents d ' +
        'JOIN knowledge_revisions r ON r.revision_id=d.current_revision WHERE r.course_id=?', [id]);
      const paths: string[] = await this.deleteDocuments(rows.map((row: StudyRow): string => row['id'] as string));
      await this.database.execute('DELETE FROM knowledge_folders WHERE id=?', [id]);
      return paths;
    }));
  }
  private async deleteDocuments(ids: string[]): Promise<string[]> {
    const paths: Set<string> = new Set<string>();
    for (const id of ids) {
      const rows: StudyRow[] = await this.database.query("SELECT DISTINCT file_path FROM knowledge_revisions WHERE document_id=? AND file_path<>''", [id]);
      for (const row of rows) paths.add(row['file_path'] as string);
    }
    for (const id of ids) {
      await this.database.execute("INSERT OR IGNORE INTO knowledge_flags (key) SELECT ? FROM knowledge_revisions WHERE document_id=? AND source='builtin' AND title=?",
        [NETWORK_EXAMPLE_REMOVED, id, NETWORK_EXAMPLE_TITLE]);
      await this.database.execute('DELETE FROM knowledge_chunks WHERE document_id=?', [id]);
      await this.database.execute('DELETE FROM knowledge_revisions WHERE document_id=?', [id]);
      await this.database.execute('DELETE FROM knowledge_documents WHERE id=?', [id]);
    }
    return Array.from(paths).sort();
  }
  async search(query: string, courseId?: string, limit: number = 5): Promise<KnowledgeHit[]> {
    const candidates: KnowledgeHit[] = await this.access.serialized(async () => {
      const rows: StudyRow[] = await this.database.query('SELECT c.*, r.course_id, r.course_name, r.title FROM knowledge_chunks c JOIN knowledge_documents d ON d.current_revision=c.revision_id JOIN knowledge_revisions r ON r.revision_id=c.revision_id WHERE d.enabled=1' + (courseId !== undefined ? ' AND r.course_id=?' : ''), courseId !== undefined ? [courseId] : []);
      return rows.map((row: StudyRow): KnowledgeHit => ({ id: row['id'] as string, documentId: row['document_id'] as string, revisionId: row['revision_id'] as string, courseId: row['course_id'] as string, courseName: row['course_name'] as string, title: row['title'] as string, heading: row['heading'] as string, text: row['text'] as string, page: row['page'] === null ? undefined : row['page'] as number, index: row['position'] as number, score: 0 }));
    });
    return new KnowledgeSearchService().search(query, candidates, limit);
  }
}
