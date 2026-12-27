
import { CourseImportDraft } from './CourseImportModels';

export interface CoursePageBlock {
  id: string;
  kind: string;
  text: string;
  row: number;
  column: number;
  rowSpan: number;
  columnSpan: number;
  x: number;
  y: number;
  width: number;
  height: number;
}

export interface CoursePageRegion {
  id: string;
  kind: string;
  label: string;
  blocks: CoursePageBlock[];
}

export interface CoursePageSnapshot {
  version: number;
  requestId: string;
  origin: string;
  coverage: string;
  issues: string[];
  regions: CoursePageRegion[];
}

export interface CourseCandidateEntry {

  title: string;
  teacher: string;
  location: string;
  weekday: string;
  sections: string;
  weeks: string;
  titleEvidence: string[];
  weekdayEvidence: string[];
  sectionsEvidence: string[];
  weeksEvidence: string[];
}

export interface CourseAICandidate {
  academicTerm: string;
  coverage: string;
  entries: CourseCandidateEntry[];
  accountedBlockIds: string[];
}

export interface CourseCandidateResult {
  ok: boolean;
  errors: string[];
  draft?: CourseImportDraft;
}

export interface CourseAgentOutcome {
  status: string;
  text: string;
  draft?: CourseImportDraft;
  errorCode?: string;
  retryable?: boolean;
  requests?: number;
  taskId?: string;
  runId?: string;
}

export interface CourseRecognitionOptions {
  readTimeoutMs: number;
  totalTimeoutMs: number;
}

export interface CourseImportAction {
  id: string;
  sessionId: string;
  messageId: number;
  callId: string;
  state: string;
  result: string;
}

export interface CourseImportCommit {

  id: string;
  expectedImportId: string;
  actionId: string;
}
