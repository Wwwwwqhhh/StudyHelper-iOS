export type KnowledgeFormat = 'md' | 'markdown' | 'txt' | 'pdf' | 'ppt' | 'pptx' | 'png' | 'jpg' | 'jpeg' | 'webp';

export function isKnowledgeVisual(format: KnowledgeFormat): boolean {
  return ['pdf', 'ppt', 'pptx', 'png', 'jpg', 'jpeg', 'webp'].includes(format);
}
export type KnowledgeSource = 'builtin' | 'personal';
export interface KnowledgePage { page: number; text: string; }
export interface KnowledgeCourse { id: string; name: string; documentCount: number; enabledCount: number; }
export interface KnowledgeImportInput {
  courseId: string;
  courseName: string;
  title: string;
  format: KnowledgeFormat;
  source: KnowledgeSource;
  text: string;
  pages?: KnowledgePage[];
  filePath?: string;
  replaceId?: string;
}
export interface KnowledgeDocument {
  id: string;
  revisionId: string;
  courseId: string;
  courseName: string;
  title: string;
  format: KnowledgeFormat;
  source: KnowledgeSource;
  enabled: boolean;
  text: string;
  pages: KnowledgePage[];
  filePath: string;
  createdAt: number;
  updatedAt: number;
}
export interface KnowledgeChunk { heading: string; text: string; page?: number; index: number; }
export interface KnowledgeHit extends KnowledgeChunk {
  id: string;
  documentId: string;
  revisionId: string;
  courseId: string;
  courseName: string;
  title: string;
  score: number;
}
