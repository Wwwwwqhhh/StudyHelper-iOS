
import { DemoMessage } from './StudyModels';

export type StudyValue = string | number | null;
export type StudyRow = Record<string, StudyValue>;

// Native RDB and desktop SQLite tests use the same repository logic.
export interface StudyDatabase {
  execute(sql: string, args: StudyValue[]): Promise<void>;
  query(sql: string, args: StudyValue[]): Promise<StudyRow[]>;
  begin(): Promise<void>;
  commit(): Promise<void>;
  rollback(): Promise<void>;
}

export interface StudySession {
  tutoring?: boolean;
  chatMode?: string;
  id: string;
  title: string;
  mode: string;
  model: string;
  createdAt: number;
  updatedAt: number;
  taskStage: number;
  pendingTask: boolean;
  messageCount: number;
}

export interface StudyConversation {
  session: StudySession;
  messages: DemoMessage[];
}
