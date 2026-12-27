import { WrongQuestionStore } from '../services/WrongQuestionStore';
import { WrongQuestionStudyService } from '../services/WrongQuestionStudyService';
import { WrongQuestionNotesService } from '../services/WrongQuestionNotesService';
import { WrongQuestionAnswerDraftService } from '../services/WrongQuestionAnswerDraftService';
import { drainWrongQuestionImages } from '../services/WrongQuestionImageService';
import { WrongQuestion, WrongQuestionFolder, WrongQuestionAttempt, WrongQuestionNotebookSnapshot, WrongQuestionReviewDraft, WrongQuestionContent } from '../models/WrongQuestionModels';

export interface WrongQuestionNotebookPorts {
  pick(camera: boolean): Promise<string|null>;
  remove(path: string): Promise<void>;
  changed(): void;
  planReview?(folderId: number,count: number): Promise<string[]>;
  cancelReview?(): void;
}

export class CallbackWrongQuestionNotebookPorts implements WrongQuestionNotebookPorts {
  private picker: (camera: boolean) => Promise<string|null>;
  private remover: (path: string) => Promise<void>;
  private notify: () => void;
  private planner: ((folderId: number,count: number) => Promise<string[]>)|undefined;
  private canceller: () => void;
  constructor(picker: (camera: boolean) => Promise<string|null>,remover: (path: string) => Promise<void>,notify: () => void,
    planner?: (folderId: number,count: number) => Promise<string[]>,canceller: () => void=()=>{}) {
    this.picker=picker;this.remover=remover;this.notify=notify;this.planner=planner;this.canceller=canceller;
  }
  pick(camera: boolean): Promise<string|null> {return this.picker(camera);}
  remove(path: string): Promise<void> {return this.remover(path);}
  changed(): void {this.notify();}
  planReview(folderId: number,count: number): Promise<string[]> {return this.planner?this.planner(folderId,count):Promise.reject(new Error('Agent 模型尚未配置'));}
  cancelReview(): void {this.canceller();}
}


export class WrongQuestionNotebookController {
  private store: WrongQuestionStore;
  private ports: WrongQuestionNotebookPorts;
  private study: WrongQuestionStudyService = new WrongQuestionStudyService();
  private notes: WrongQuestionNotesService;
  private fullAnswer: WrongQuestionNotesService;
  private fullAnswerEditing: boolean = false;
  private questionEditor: WrongQuestionNotesService;
  private referenceEditor: WrongQuestionNotesService;
  private questionEditing: boolean = false;
  private referenceEditing: boolean = false;
  private answerDraft: WrongQuestionAnswerDraftService;
  private lastAnswer: WrongQuestionContent|undefined = undefined;
  private peekTarget: string = 'answer';
  private notesEditing: boolean = false;
  private analysisOpen: boolean = false;
  private route: string = 'root';
  private folders: WrongQuestionFolder[] = [];
  private folder: WrongQuestionFolder|undefined = undefined;
  private questions: WrongQuestion[] = [];
  private filteredFolders: WrongQuestionFolder[] = [];
  private filteredQuestions: WrongQuestion[] = [];
  private folderSearch: string = '';
  private questionSearch: string = '';
  private folderQuery: string = '';
  private questionQuery: string = '';
  private folderSearchTimer: number = -1;
  private questionSearchTimer: number = -1;
  private question: WrongQuestion|undefined = undefined;
  private busy: boolean = false;
  private error: string = '';
  private confirmAnswer: boolean = false;
  private attempt: WrongQuestionAttempt|undefined = undefined;
  private graded: boolean = false;
  private gradingOpen: boolean = false;
  private gradeResult: string = '';
  private reviewQueue: string[] = [];
  private reviewIndex: number = 0;
  private reviewDrafts: WrongQuestionReviewDraft[] = [];
  private reviewImages: string[] = [];
  private reviewing: boolean = false;
  private reviewTotal: number = 0;
  private reviewDone: number = 0;
  private reviewFinished: boolean = false;
  private reviewStartedAt: number = 0;
  private reviewElapsedMs: number = 0;
  private reviewReason: string = '';
  private reviewCorrect: number = 0;
  private reviewGrades: Map<string,boolean> = new Map<string,boolean>();
  private generation: number = 0;
  draftTitle: string = '';
  draftText: string = '';
  draftImages: string[] = [];
  draftAnswer: string = '';
  draftNotes: string = '';
  answerText: string = '';
  answerImages: string[] = [];
  expandedInput: boolean = false;
  constructor(store: WrongQuestionStore,ports: WrongQuestionNotebookPorts) {
    this.store=store;this.ports=ports;
    this.notes=new WrongQuestionNotesService((id: string,text: string): Promise<void>=>this.store.updateNotes(id,text),()=>this.changed());
    this.fullAnswer=new WrongQuestionNotesService(async (id: string,text: string): Promise<void>=>{
      await this.store.updateFullAnswer(id,text);


      if(this.question?.id===id){this.question.analysis=text;this.question.answer=text;}
    },()=>this.changed());
    this.questionEditor=new WrongQuestionNotesService((id: string,text: string): Promise<void>=>this.persistContent(id,text,false),()=>this.changed());
    this.referenceEditor=new WrongQuestionNotesService((id: string,text: string): Promise<void>=>this.persistContent(id,text,true),()=>this.changed());
    this.answerDraft=new WrongQuestionAnswerDraftService((id: string,content: WrongQuestionContent): Promise<void>=>this.store.saveAnswerDraft(id,content),()=>this.changed());
  }
  snapshot(): WrongQuestionNotebookSnapshot {
    return {route:this.route,folders:this.folders,folder:this.folder,questions:this.questions,question:this.question,
      filteredFolders:this.filteredFolders,filteredQuestions:this.filteredQuestions,folderSearch:this.folderSearch,questionSearch:this.questionSearch,
      busy:this.busy,error:this.error,draftTitle:this.draftTitle,draftText:this.draftText,draftImages:this.draftImages,
      draftAnswer:this.draftAnswer,draftNotes:this.draftNotes,answerText:this.answerText,answerImages:this.answerImages,
      answerOpen:this.study.answerOpen,notesOpen:this.study.notesOpen,answered:this.study.answered,confirmAnswer:this.confirmAnswer,
      lastAnswer:this.lastAnswer,lastAnswerOpen:this.study.lastAnswerOpen,answerSaveStatus:this.reviewing?'':this.answerDraft.status,peekTarget:this.peekTarget,
      expandedInput:this.expandedInput,canGrade:this.attempt!==undefined&&!this.graded,graded:this.graded,
      reviewing:this.reviewing,reviewTotal:this.reviewTotal,reviewPage:this.reviewing?this.reviewIndex+1:0,reviewDone:this.reviewDone,reviewFinished:this.reviewFinished,
      notesText:this.notes.text,notesStatus:this.notes.status,notesEditing:this.notesEditing,analysisOpen:this.analysisOpen,
      fullAnswerText:this.fullAnswer.text,fullAnswerStatus:this.fullAnswer.status,fullAnswerEditing:this.fullAnswerEditing,
      dueCount:this.questions.filter((q: WrongQuestion): boolean=>q.review.dueAt<=Date.now()).length,
      nextDueAt:this.questions.length?Math.min(...this.questions.map((q: WrongQuestion): number=>q.review.dueAt)):null,
      gradingOpen:this.gradingOpen,submittedAnswer:this.attempt?.content,gradeResult:this.gradeResult,
      questionEditing:this.questionEditing,referenceEditing:this.referenceEditing,
      questionEdit:this.editorContent('question'),referenceEdit:this.editorContent('answer'),
      questionSaveStatus:this.questionEditor.status,referenceSaveStatus:this.referenceEditor.status,
      reviewCorrect:this.reviewCorrect,reviewElapsedMs:this.reviewElapsedMs,reviewReason:this.reviewReason};
  }
  changed(): void {this.ports.changed();}
  clearError(): void {this.error='';this.changed();}
  private filterLists(): void {
    this.filteredFolders=this.folders.filter((f: WrongQuestionFolder): boolean=>f.name.toLocaleLowerCase().includes(this.folderQuery));
    this.filteredQuestions=this.questions.filter((q: WrongQuestion): boolean=>(q.title+'\n'+q.content.text).toLocaleLowerCase().includes(this.questionQuery));
  }
  changeFolderSearch(text: string): void {
    this.folderSearch=text;if(this.folderSearchTimer!==-1)clearTimeout(this.folderSearchTimer);
    this.folderSearchTimer=setTimeout(()=>{this.folderSearchTimer=-1;this.folderQuery=this.folderSearch.trim().toLocaleLowerCase();this.filterLists();this.changed();},200);this.changed();
  }
  changeQuestionSearch(text: string): void {
    this.questionSearch=text;if(this.questionSearchTimer!==-1)clearTimeout(this.questionSearchTimer);
    this.questionSearchTimer=setTimeout(()=>{this.questionSearchTimer=-1;this.questionQuery=this.questionSearch.trim().toLocaleLowerCase();this.filterLists();this.changed();},200);this.changed();
  }
  private async run(operation: () => Promise<void>): Promise<boolean> {


    if(this.busy)return false;this.busy=true;this.error='';this.changed();
    try{await operation();return true;}catch(error){this.error=(error as Error).message;return false;}
    finally{this.busy=false;this.changed();}
  }
  private async refresh(): Promise<void> {
    this.folders=await this.store.listFolders();


    if(this.folder!==undefined){const id: number=this.folder.id;this.folder=this.folders.find((f: WrongQuestionFolder): boolean=>f.id===id);
      this.questions=this.folder===undefined?[]:await this.store.listQuestions(id);}
    this.filterLists();
  }
  private async cleanup(): Promise<void> {
    const failed: number=await drainWrongQuestionImages(this.store,(path: string): Promise<void>=>this.ports.remove(path));


    if(failed)this.error='记录已移除，仍有 '+failed.toString()+' 张本地图片待清理；重新进入错题本时会重试。';
  }
  load(): Promise<boolean> {return this.run(async()=>{await this.refresh();await this.cleanup();});}
  createFolder(name: string): Promise<boolean> {return this.run(async()=>{await this.store.createFolder(name);await this.refresh();});}
  renameFolder(id: number,name: string): Promise<boolean> {return this.run(async()=>{await this.store.renameFolder(id,name);await this.refresh();});}
  deleteFolder(id: number): Promise<boolean> {return this.run(async()=>{await this.store.deleteFolder(id);this.folder=undefined;this.questions=[];this.route='root';await this.refresh();await this.cleanup();});}
  clearFolders(): Promise<boolean> {return this.run(async()=>{await this.store.clearFolders();await this.refresh();await this.cleanup();});}
  deleteQuestion(id: string): Promise<boolean> {return this.run(async()=>{


    if(this.route!=='folder'||this.folder===undefined)throw new Error('请在错题夹内删除错题');
    await this.store.deleteQuestion(this.folder.id,id);
    this.questions=this.questions.filter((question: WrongQuestion): boolean=>question.id!==id);
    this.filterLists();
    this.folder.count=this.questions.length;
    for(const folder of this.folders)if(folder.id===this.folder.id)folder.count=this.questions.length;


    if(this.question?.id===id){this.question=undefined;this.notes.bind('','');this.notesEditing=false;}

    try{await this.refresh();}catch{this.error='错题已删除，列表刷新失败；重新进入错题夹后可刷新。';}
    try{await this.cleanup();}catch{this.error='错题已删除，本地图片待清理；重新进入错题本时会重试。';}
  });}
  openFolder(id: number): Promise<boolean> {return this.run(async()=>{
    this.folders=await this.store.listFolders();this.folder=this.folders.find((f: WrongQuestionFolder): boolean=>f.id===id);


    if(this.folder===undefined)throw new Error('错题夹不存在');this.questions=await this.store.listQuestions(id);
    this.filterLists();
    this.route='folder';this.reviewFinished=false;this.generation+=1;
  });}
  saveSort(type: string,ascending: boolean): Promise<boolean> {return this.run(async()=>{


    if(this.folder===undefined)return;await this.store.saveSort(this.folder.id,type,ascending);await this.refresh();
  });}
  toggleSortDirection(): Promise<boolean> {


    if(this.folder===undefined)return Promise.resolve(false);
    return this.saveSort(this.folder.sortType,!this.folder.ascending);
  }
  beginCreate(): void {


    if(this.busy||this.folder===undefined)return;this.draftTitle='';this.draftText='';this.draftImages=[];this.draftAnswer='';this.draftNotes='';
    this.error='';this.route='create';this.generation+=1;this.changed();
  }
  openChaoxing(): void {if(!this.busy){this.route='chaoxing';this.error='';this.generation+=1;this.changed();}}
  setExternalBusy(value: boolean): void {this.busy=value;this.changed();}
  saveDraft(): Promise<boolean> {return this.run(async()=>{


    if(this.folder===undefined)throw new Error('请先选择错题夹');
    const saved: WrongQuestion=await this.store.createQuestion(this.folder.id,{title:this.draftTitle,content:{text:this.draftText,images:this.draftImages},answer:this.draftAnswer,notes:this.draftNotes});
    this.draftImages=[];this.route='folder';this.generation+=1;await this.refresh();


    if(!saved.analysis?.trim())this.error='错题已保存，完整答案未生成；打开答案区可补生成。';
  });}
  async pick(camera: boolean,answer: boolean): Promise<boolean> {


    if(answer&&this.reviewing&&this.graded)return false;
    const generation: number=this.generation;
    return this.run(async()=>{
      const list: string[]=answer?this.answerImages:this.draftImages;if(list.length>=8)throw new Error('每次最多保存 8 张图片');
      const image: string|null=await this.ports.pick(camera);if(image===null)return;


      if(generation!==this.generation){await this.store.queueCleanup([image]);await this.cleanup();return;}


      if(answer){
        this.answerImages=this.answerImages.concat([image]);if(this.reviewing)this.reviewImages.push(image);
        await this.requireAnswerSaved();
      }else this.draftImages=this.draftImages.concat([image]);
    });
  }
  removeDraftImage(path: string,answer: boolean): Promise<boolean> {


    if(answer&&this.reviewing&&this.graded)return Promise.resolve(false);
    return this.run(async()=>{


    if(answer){this.answerImages=this.answerImages.filter((p: string): boolean=>p!==path);await this.requireAnswerSaved();}
    else this.draftImages=this.draftImages.filter((p: string): boolean=>p!==path);


    if(!answer||!this.reviewing){await this.store.queueCleanup([path]);await this.cleanup();}
  });}
  private async loadQuestion(id: string,expectedGeneration: number=this.generation,review: boolean=this.reviewing): Promise<void> {
    const loaded: WrongQuestion=await this.store.openQuestion(id);
    const draft: WrongQuestionContent=review?{text:'',images:[]}:await this.store.readAnswerDraft(id);
    const last: WrongQuestionContent|undefined=await this.store.readLastWrongAnswer(id);


    if(expectedGeneration!==this.generation)throw new Error('已取消回顾计划');
    this.answerDraft.bind(review?'':id,draft);this.lastAnswer=last;this.peekTarget='answer';
    this.fullAnswer.bind(id,loaded.analysis||loaded.answer);this.fullAnswerEditing=false;
    this.question=loaded;this.notes.bind(id,loaded.notes);this.notesEditing=false;this.analysisOpen=false;this.study.reset();this.confirmAnswer=false;this.attempt=undefined;
    this.questionEditor.bind(id,JSON.stringify(loaded.content));this.referenceEditor.bind(id,JSON.stringify({text:loaded.answer,images:loaded.answerImages}));
    this.questionEditing=false;this.referenceEditing=false;
    this.graded=false;this.gradingOpen=false;this.gradeResult='';this.answerText=draft.text;this.answerImages=draft.images.slice();this.expandedInput=false;this.route='detail';this.generation+=1;
  }
  openQuestion(id: string): Promise<boolean> {return this.run(async()=>{await this.requireNotesSaved();await this.requireAnswerSaved();await this.loadQuestion(id,this.generation,false);this.reviewing=false;});}
  requestAnswer(): void {this.peekTarget='answer';this.confirmAnswer=this.study.requestAnswer()==='confirm';this.changed();}
  requestLastAnswer(): void {if(this.reviewing)return;this.peekTarget='lastAnswer';this.confirmAnswer=this.study.requestLastAnswer()==='confirm';this.changed();}
  confirmPeek(): void {this.study.confirmPeek(this.peekTarget);this.confirmAnswer=false;this.changed();}
  cancelPeek(): void {this.confirmAnswer=false;this.changed();}
  toggleNotes(): void {this.study.toggleNotes();this.changed();}
  toggleAnalysis(): boolean {


    if(this.busy||this.question===undefined)return false;
    this.analysisOpen=!this.analysisOpen;this.changed();
    return this.analysisOpen&&!this.question.analysis?.trim();
  }
  editNotes(): void {


    if(this.busy||this.question===undefined)return;
    this.notesEditing=true;this.study.notesOpen=true;this.changed();
  }
  changeNotes(text: string): void {if(this.question!==undefined)this.notes.change(text);}
  private editor(target: string): WrongQuestionNotesService {return target==='question'?this.questionEditor:this.referenceEditor;}
  private editorContent(target: string): WrongQuestionContent {
    const text: string=this.editor(target).text;return text?JSON.parse(text) as WrongQuestionContent:{text:'',images:[]};
  }
  private async persistContent(id: string,text: string,reference: boolean): Promise<void> {
    const value: WrongQuestionContent=JSON.parse(text) as WrongQuestionContent;
    await this.store.updateContent(id,value,reference);


    if(this.question?.id===id){if(reference){this.question.answer=value.text;this.question.answerImages=value.images.slice();}else this.question.content=value;}
  }
  editContent(target: string): void {


    if(this.busy||this.reviewing||this.question===undefined)return;


    if(target!=='question'&&this.question.analysis?.trim())return;


    if(target==='question')this.questionEditing=true;else {this.referenceEditing=true;this.study.answerOpen=true;}
    this.changed();
  }
  changeContentText(target: string,text: string): void {


    if(this.busy||this.reviewing||this.question===undefined)return;


    if(target!=='question'&&this.question.analysis?.trim())return;
    const content: WrongQuestionContent=this.editorContent(target);content.text=text;this.editor(target).change(JSON.stringify(content));
  }
  async flushContent(): Promise<boolean> {
    const question: boolean=await this.questionEditor.flush();const answer: boolean=await this.referenceEditor.flush();return question&&answer;
  }
  pickContentImage(target: string,camera: boolean,replace: string=''): Promise<boolean> {


    if(this.reviewing||this.question===undefined)return Promise.resolve(false);


    if(target!=='question'&&this.question.analysis?.trim())return Promise.resolve(false);
    const generation: number=this.generation;
    return this.run(async()=>{
      const content: WrongQuestionContent=this.editorContent(target);


      if(!replace&&content.images.length>=8)throw new Error('每次最多保存 8 张图片');
      const path: string|null=await this.ports.pick(camera);if(path===null)return;


      if(generation!==this.generation){await this.store.queueCleanup([path]);await this.cleanup();return;}


      if(replace)content.images=content.images.map((image: string): string=>image===replace?path:image);else content.images.push(path);
      this.editor(target).change(JSON.stringify(content));


      if(replace)await this.store.queueCleanup([replace]);


      if(!await this.flushContent())throw new Error('图片自动保存失败，编辑内容已保留');await this.cleanup();
    });
  }
  removeContentImage(target: string,path: string): Promise<boolean> {


    if(this.reviewing||this.question===undefined)return Promise.resolve(false);


    if(target!=='question'&&this.question.analysis?.trim())return Promise.resolve(false);
    return this.run(async()=>{
      const content: WrongQuestionContent=this.editorContent(target);content.images=content.images.filter((item: string): boolean=>item!==path);
      this.editor(target).change(JSON.stringify(content));await this.store.queueCleanup([path]);


      if(!await this.flushContent())throw new Error('题目不能为空，或自动保存失败；编辑内容已保留');await this.cleanup();
    });
  }
  editFullAnswer(): void {


    if(this.busy||this.question===undefined||this.route!=='detail')return;
    this.fullAnswerEditing=true;


    if(!this.study.answerOpen)this.requestAnswer();else this.changed();
  }
  changeFullAnswer(text: string): void {


    if(this.busy||this.question===undefined||!this.fullAnswerEditing)return;
    this.fullAnswer.change(text);
  }
  flushFullAnswer(): Promise<boolean> {return this.fullAnswer.flush();}
  async flushNotes(): Promise<boolean> {
    const success: boolean=await this.notes.flush();


    if(success&&this.question!==undefined)this.question.notes=this.notes.text;
    return success;
  }
  generateAnalysis(generate: (question: WrongQuestion) => Promise<string>): Promise<boolean> {
    return this.run(async (): Promise<void> => {


      if(this.route!=='detail'||this.question===undefined)throw new Error('请先打开一道错题');


      if(this.question.analysis?.trim())return;
      await this.requireNotesSaved();
      this.referenceEditing=false;
      const id: string = this.question.id;
      const revision: number = this.generation;
      const question: WrongQuestion = JSON.parse(JSON.stringify(this.question)) as WrongQuestion;
      const analysis: string = await generate(question);


      if(revision!==this.generation||this.question?.id!==id||this.route!=='detail')throw new Error('已离开原题，未保存答案');
      await this.store.saveAnalysis(id,analysis);


      if(revision!==this.generation||this.question?.id!==id)return;
      const saved: WrongQuestion|undefined=await this.store.readQuestion(id);


      if(revision!==this.generation||this.question?.id!==id)return;
      this.question.analysis=saved?.analysis;this.fullAnswer.bind(id,saved?.analysis||'');this.fullAnswerEditing=false;this.analysisOpen=true;
    });
  }
  private async requireNotesSaved(): Promise<void> {


    if(!await this.flushFullAnswer())throw new Error('答案自动保存失败，编辑内容已保留，请重试。');


    if(!await this.flushContent())throw new Error('题目或答案自动保存失败，请保留非空题目后重试。');


    if(!await this.flushNotes())throw new Error('备注自动保存失败，内容已保留，请稍后重试。');
  }
  changeAnswer(text: string): void {


    if(this.busy||this.question===undefined||this.route!=='detail'||this.reviewing&&this.graded)return;
    this.answerText=text;if(!this.reviewing)this.answerDraft.change({text:this.answerText,images:this.answerImages});this.changed();
  }
  async flushAnswer(): Promise<boolean> {


    if(this.reviewing||this.question===undefined||this.route!=='detail')return true;
    this.answerDraft.change({text:this.answerText,images:this.answerImages});return this.answerDraft.flush();
  }
  private async requireAnswerSaved(): Promise<void> {


    if(!await this.flushAnswer())throw new Error('回答草稿自动保存失败，内容已保留，请重试。');
  }
  openGrading(): void {if(this.attempt!==undefined&&!this.busy){this.gradingOpen=true;this.changed();}}
  closeGrading(): void {if(!this.busy){this.gradingOpen=false;this.changed();}}
  submit(): Promise<boolean> {return this.run(async()=>{


    if(this.question===undefined)throw new Error('错题不存在');


    if(this.reviewing&&this.reviewGrades.has(this.question.id))throw new Error('本题本轮已批改，不能再次作答');
    await this.requireNotesSaved();
    await this.requireAnswerSaved();
    this.attempt=await this.store.submitAnswer(this.question.id,{text:this.answerText,images:this.answerImages},Date.now(),!this.reviewing);


    if(!this.reviewing)this.answerDraft.acceptSubmission();this.answerText='';this.answerImages=[];this.graded=false;this.study.acceptSubmission();this.confirmAnswer=false;
    this.question._if_answered=true;this.question.lastAnsweredAt=this.attempt.submittedAt;
    this.expandedInput=false;this.gradeResult='';this.gradingOpen=true;

    try{await this.refresh();}catch{this.error='回答已保存，列表刷新失败；重新进入错题夹后可刷新。';}
  });}
  grade(correct: boolean): Promise<boolean> {return this.run(async()=>{


    if(this.attempt===undefined||this.graded)throw new Error('请先提交新的回答');
    this.question=await this.store.gradeAnswer(this.attempt.id,correct);this.graded=true;this.gradeResult=correct?'correct':'wrong';


    if(!correct)this.lastAnswer=JSON.parse(JSON.stringify(this.attempt.content)) as WrongQuestionContent;


    if(this.reviewing){
      this.reviewGrades.set(this.question.id,correct);this.reviewDone=this.reviewGrades.size;
      this.reviewCorrect=Array.from(this.reviewGrades.values()).filter((value: boolean): boolean=>value).length;


      if(this.reviewDone===this.reviewTotal)await this.completeReview('completed');
    }
    try{await this.refresh();}catch{this.error='批改已保存，列表刷新失败；重新进入错题夹可刷新。';}
  });}
  private reviewCount(count: number|undefined): number {
    const selected: number=count===undefined?this.questions.length:count;


    if(!Number.isInteger(selected)||selected<1||selected>this.questions.length)throw new Error('回顾题量应为 1 至 '+this.questions.length.toString()+' 的整数');
    return selected;
  }
  private async enterReview(ids: string[],expectedGeneration: number=this.generation): Promise<void> {
    await this.loadQuestion(ids[0],expectedGeneration,true);this.reviewQueue=ids.slice();this.reviewIndex=0;this.reviewDrafts=[];this.reviewImages=[];
    this.reviewTotal=ids.length;this.reviewDone=0;this.reviewFinished=false;this.reviewing=true;
    this.reviewGrades.clear();this.reviewCorrect=0;this.reviewStartedAt=Date.now();this.reviewElapsedMs=0;this.reviewReason='';
  }
  startReview(count?: number): Promise<boolean> {const generation: number=this.generation;return this.run(async()=>{


    if(this.folder===undefined)return;await this.requireNotesSaved();await this.requireAnswerSaved();await this.refresh();


    if(generation!==this.generation)throw new Error('已取消回顾计划');
    const ordered: WrongQuestion[]=this.questions.slice();
    ordered.sort((a: WrongQuestion,b: WrongQuestion): number=>a.review.dueAt-b.review.dueAt||a.review.ease-b.review.ease||a.id.localeCompare(b.id));


    if(!ordered.length)throw new Error('这个错题夹还没有题目');
    await this.enterReview(ordered.slice(0,this.reviewCount(count)).map((q: WrongQuestion): string=>q.id),generation);
  });}
  startSmartReview(count: number): Promise<boolean> {const generation: number=this.generation;return this.run(async()=>{


    if(this.folder===undefined)throw new Error('请先打开错题夹');
    await this.requireNotesSaved();await this.requireAnswerSaved();await this.refresh();this.reviewCount(count);


    if(generation!==this.generation)throw new Error('已取消回顾计划');


    if(this.ports.planReview===undefined)throw new Error('Agent 模型尚未配置');
    const folderId: number=this.folder.id;
    const ids: string[]=await this.ports.planReview(folderId,count);


    if(generation!==this.generation)throw new Error('已取消回顾计划');
    const current: WrongQuestion[]=await this.store.listQuestions(folderId);


    if(!Array.isArray(ids)||ids.length!==count||ids.some((id: string,index: number): boolean=>typeof id!=='string'||ids.indexOf(id)!==index||!current.some((q: WrongQuestion): boolean=>q.id===id)))throw new Error('Agent 回顾计划数量、归属或重复校验未通过');


    if(generation!==this.generation)throw new Error('已取消回顾计划');
    await this.enterReview(ids,generation);
  });}
  cancelSmartReview(): void {this.generation+=1;this.ports.cancelReview?.();}
  private rememberReviewDraft(): void {


    if(this.question===undefined)return;
    const id: string=this.question.id;
    this.reviewDrafts=this.reviewDrafts.filter((draft: WrongQuestionReviewDraft): boolean=>draft.questionId!==id);
    this.reviewDrafts.push({questionId:id,text:this.answerText,images:this.answerImages.slice(),attempt:this.attempt,graded:this.graded,gradeResult:this.gradeResult});
  }
  jumpReview(page: number): Promise<boolean> {


    if(!this.reviewing||!Number.isInteger(page)||page<1||page>this.reviewQueue.length)return Promise.resolve(false);


    if(page===this.reviewIndex+1)return Promise.resolve(true);
    return this.run(async()=>{
      await this.requireNotesSaved();await this.requireAnswerSaved();this.rememberReviewDraft();
      await this.loadQuestion(this.reviewQueue[page-1]);this.reviewIndex=page-1;
      const draft: WrongQuestionReviewDraft|undefined=this.reviewDrafts.find((d: WrongQuestionReviewDraft): boolean=>d.questionId===this.question?.id);


      if(draft!==undefined){
        this.answerText=draft.text;this.answerImages=draft.images.slice();
        this.attempt=draft.attempt;this.graded=draft.graded;this.gradeResult=draft.gradeResult;
      }


      if(this.question!==undefined&&this.reviewGrades.has(this.question.id)){
        this.graded=true;this.gradeResult=this.reviewGrades.get(this.question.id)?'correct':'wrong';
        this.study.acceptSubmission();
      }
    });
  }
  nextReview(): Promise<boolean> {return this.jumpReview(this.reviewIndex+2);}
  previousReview(): Promise<boolean> {return this.jumpReview(this.reviewIndex);}
  private async completeReview(reason: string): Promise<void> {
    await this.requireNotesSaved();await this.clearReviewAnswers();
    this.reviewElapsedMs=Math.max(0,Date.now()-this.reviewStartedAt);this.reviewReason=reason;
    this.reviewFinished=true;this.reviewing=false;this.gradingOpen=false;this.expandedInput=false;
    this.route=reason==='exit'?'folder':'summary';this.generation+=1;
  }
  finishReview(reason: string='submitted'): Promise<boolean> {


    if(!this.reviewing)return Promise.resolve(false);return this.run(()=>this.completeReview(reason));
  }
  private async clearReviewAnswers(): Promise<void> {

    await this.store.queueCleanup(this.reviewImages);this.reviewImages=[];
    this.discardAnswers();this.attempt=undefined;this.graded=false;this.gradeResult='';this.study.reset();
    try{await this.cleanup();}catch{this.error='本轮已结束，部分临时图片待下次进入时清理。';}
  }
  private discardAnswers(): void {

    this.answerText='';this.answerImages=[];this.reviewDrafts=[];this.reviewQueue=[];
  }
  private discard(paths: string[]): void {


    if(!paths.length)return;
    this.store.queueCleanup(paths).then(()=>this.cleanup()).then(()=>this.changed()).catch(()=>{this.error='未保存图片清理失败，请重新进入错题本重试';this.changed();});
  }
  back(): boolean {


    if(this.route==='root')return false;if(this.busy)return true;


    if(this.gradingOpen){this.closeGrading();return true;}


    if(this.route==='detail'&&this.expandedInput){this.expandedInput=false;this.changed();return true;}


    if(this.route==='detail'&&this.reviewing){this.finishReview('exit');return true;}


    if(this.route==='detail'&&(this.fullAnswer.dirty()||this.questionEditor.dirty()||this.referenceEditor.dirty()||this.notes.dirty()||this.answerDraft.dirty()||JSON.stringify(this.answerDraft.content)!==JSON.stringify({text:this.answerText,images:this.answerImages}))){
      this.run(async()=>{await this.requireNotesSaved();await this.requireAnswerSaved();this.leavePage();});return true;
    }
    this.leavePage();return true;
  }
  private leavePage(): void {
    this.generation+=1;this.error='';this.confirmAnswer=false;


    if(this.route==='create'){this.discard(this.draftImages);this.draftImages=[];this.route='folder';}
    else if(this.route==='detail'||this.route==='summary'){this.discardAnswers();this.reviewing=false;this.route='folder';}
    else{const wasChaoxing: boolean=this.route==='chaoxing';this.route='root';this.folder=undefined;this.questions=[];if(wasChaoxing)this.load();}
    this.changed();
  }
  async close(): Promise<void> {
    this.cancelSmartReview();if(this.folderSearchTimer!==-1)clearTimeout(this.folderSearchTimer);if(this.questionSearchTimer!==-1)clearTimeout(this.questionSearchTimer);
    this.generation+=1;await this.flushFullAnswer();await this.flushContent();await this.flushNotes();


    if(this.reviewing){await this.clearReviewAnswers();this.reviewing=false;}else await this.flushAnswer();
    this.discard(this.draftImages);this.draftImages=[];
  }
}
