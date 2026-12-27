export interface WrongQuestionContent { text: string; images: string[]; }
export interface ChaoxingWrongImportScope { term: string; titles: string[]; bindings: string[]; }
export interface WrongQuestionInput { title: string; content: WrongQuestionContent; answer?: string; notes?: string; analysis?: string; sourceKey?: string; initialAnswer?: WrongQuestionContent; answerImages?: string[]; sourceWork?: string; titlePending?: boolean; }
export interface WrongQuestionExample {
  input: WrongQuestionInput; uploadedAt: number; lastAnsweredAt: number|null; lastWrongAt: number|null;
}
export interface WrongQuestionExampleFolder { name: string; questions: WrongQuestionExample[]; }
export interface WrongQuestionFolder {
  id: number; name: string; source: string; sourceKey: string; createdAt: number;
  sortType: string; ascending: boolean; count: number;
}
export interface WrongQuestionReviewState {
  ease: number; repetitions: number; intervalDays: number; dueAt: number; wrongCount: number; lastGradedAt: number | null;
}
export interface WrongQuestion {
  id: string; folderId: number; title: string; content: WrongQuestionContent; answer: string; notes: string; analysis?: string;
  _if_answered: boolean; uploadedAt: number; lastAnsweredAt: number | null; lastWrongAt: number | null;
  review: WrongQuestionReviewState; sourceKey: string; answerImages: string[]; sourceWork: string; titlePending: boolean;
}
export interface WrongQuestionAttempt { id: string; questionId: string; content: WrongQuestionContent; submittedAt: number; correct: boolean | null; }
export interface WrongQuestionReviewDraft {
  questionId: string; text: string; images: string[]; attempt?: WrongQuestionAttempt; graded: boolean; gradeResult: string;
}
export interface ChaoxingWrongImportResult { imported: number; folderId: number|null; sourceKeys: string[]; }
export interface ChaoxingWrongSiteQuestion { key: string; title: string; content: WrongQuestionContent; answer: string; notes: string; answerImages?: string[]; initialAnswer?: WrongQuestionContent; number?: number; }
export interface ChaoxingWrongSitePage {
  url: string; account: string; course: string; clazz: string; work: string; graded: boolean;
  questions: ChaoxingWrongSiteQuestion[]; issues: string[];
  complete?: boolean; next?: string; total?: number; count?: number; title?: string;
}

export interface WrongQuestionNotebookSnapshot {
  route: string; folders: WrongQuestionFolder[]; folder?: WrongQuestionFolder; questions: WrongQuestion[]; question?: WrongQuestion;
  filteredFolders: WrongQuestionFolder[]; filteredQuestions: WrongQuestion[]; folderSearch: string; questionSearch: string;
  busy: boolean; error: string; draftTitle: string; draftText: string; draftImages: string[]; draftAnswer: string; draftNotes: string;
  answerText: string; answerImages: string[]; answerOpen: boolean; notesOpen: boolean; confirmAnswer: boolean;
  lastAnswer?: WrongQuestionContent; lastAnswerOpen: boolean; answerSaveStatus: string; peekTarget: string;
  answered: boolean; expandedInput: boolean; canGrade: boolean; graded: boolean; reviewing: boolean;
  reviewTotal: number; reviewPage: number; reviewDone: number; reviewFinished: boolean; dueCount: number; nextDueAt: number|null;
  notesText: string; notesStatus: string; notesEditing: boolean; analysisOpen?: boolean;
  gradingOpen: boolean; submittedAnswer?: WrongQuestionContent; gradeResult: string;
  questionEditing?: boolean; referenceEditing?: boolean; questionEdit?: WrongQuestionContent; referenceEdit?: WrongQuestionContent;
  questionSaveStatus?: string; referenceSaveStatus?: string;
  fullAnswerText?: string; fullAnswerStatus?: string; fullAnswerEditing?: boolean;
  reviewCorrect?: number; reviewElapsedMs?: number; reviewReason?: string;
}
export function emptyWrongQuestionNotebookSnapshot(): WrongQuestionNotebookSnapshot {
  return {route:'root',folders:[],questions:[],filteredFolders:[],filteredQuestions:[],folderSearch:'',questionSearch:'',busy:false,error:'',draftTitle:'',draftText:'',draftImages:[],draftAnswer:'',draftNotes:'',
    answerText:'',answerImages:[],answerOpen:false,notesOpen:false,confirmAnswer:false,lastAnswerOpen:false,answerSaveStatus:'',peekTarget:'answer',answered:false,expandedInput:false,
    canGrade:false,graded:false,reviewing:false,reviewTotal:0,reviewPage:0,reviewDone:0,reviewFinished:false,dueCount:0,nextDueAt:null,
    notesText:'',notesStatus:'',notesEditing:false,
    gradingOpen:false,gradeResult:''};
}

export function wrongQuestionFolderNameError(name: string): string {
  return name.trim() ? '' : '请填写错题夹名称';
}

export function wrongQuestionShortTitle(title: string): string {
  const chars: string[] = Array.from(title);
  return chars.length > 10 ? chars.slice(0, 8).join('') + '...' : title;
}
export function wrongQuestionTime(value: number | null): string {
  if (value === null) return '暂无记录';
  const d: Date = new Date(value);
  return d.getFullYear().toString() + '-' + (d.getMonth()+1).toString().padStart(2,'0') + '-' +
    d.getDate().toString().padStart(2,'0') + ' ' + d.getHours().toString().padStart(2,'0') + ':' + d.getMinutes().toString().padStart(2,'0');
}
