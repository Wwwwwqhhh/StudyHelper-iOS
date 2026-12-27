import { currentPlatform } from '../services/CurrentPlatform';
import { WrongQuestionStore } from '../services/WrongQuestionStore';
import { WrongQuestionNotebookController, CallbackWrongQuestionNotebookPorts } from '../application/WrongQuestionNotebookController';
import { WrongQuestionNotebookSnapshot, emptyWrongQuestionNotebookSnapshot, WrongQuestionFolder, WrongQuestion, wrongQuestionFolderNameError } from '../models/WrongQuestionModels';
import { pickWrongQuestionImage, removeWrongQuestionImage } from '../services/NativeWrongQuestionImages';
import { WrongQuestionCard } from '../components/WrongQuestionCard';
import { WrongQuestionContentView } from '../components/WrongQuestionContentView';
import { WrongQuestionAnswerPanel } from '../components/WrongQuestionAnswerPanel';
import { StudyColors } from '../theme/StudyTheme';
import { ChaoxingWrongQuestionsScreen } from './ChaoxingWrongQuestionsScreen';
import { IconButton } from '../components/IconButton';
import { WrongQuestionSortControl } from '../components/WrongQuestionSortControl';
import { WrongQuestionFolderCard } from '../components/WrongQuestionFolderCard';
import { WrongQuestionDisclosure } from '../components/WrongQuestionDisclosure';
import { WrongQuestionGradingPanel } from '../components/WrongQuestionGradingPanel';
import { WrongQuestionNotesEditor } from '../components/WrongQuestionNotesEditor';
import { WrongQuestionContentEditor } from '../components/WrongQuestionContentEditor';
import { WrongQuestionImageViewer } from '../components/WrongQuestionImageViewer';
import { createWrongQuestionReviewTask, WrongQuestionReviewTask } from '../services/WrongQuestionReviewNative';
import { createWrongQuestionAnalysisTask, WrongQuestionAnalysisTask } from '../services/WrongQuestionAnalysisNative';

@Component
export struct WrongQuestionsScreen {
  store: WrongQuestionStore|undefined = undefined;
  @Prop @Watch('refreshOnActivate') active: boolean = true;
  onSubpage: (value: boolean) => void = () => {};
  onBindBack: (handler: (() => boolean)|undefined) => void = () => {};
  onStudy: (question: WrongQuestion, analysis: string) => Promise<boolean> = async (): Promise<boolean> => false;
  @State private view: WrongQuestionNotebookSnapshot = emptyWrongQuestionNotebookSnapshot();
  @State private dialog: string = '';
  @State private folderName: string = '';
  @State private dialogError: string = '';
  @State private pageInput: string = '';
  @State private dialogQuestionTitle: string = '';
  @State private reviewCount: string = '';
  @State private reviewFallback: boolean = false;
  @State private imagePath: string = '';
  @State private generatingAnalysis: boolean = false;
  @State private startingStudy: boolean = false;
  private analysisTask: WrongQuestionAnalysisTask | undefined = undefined;
  private dialogQuestion: string = '';
  private reviewRequest: number = 0;
  private reviewTask: WrongQuestionReviewTask|undefined = undefined;
  private dialogFolder: number = 0;
  private controller: WrongQuestionNotebookController|undefined = undefined;
  private alive: boolean = false;
  private answerInputController: TextAreaController = new TextAreaController();
  private detailScroller: Scroller = new Scroller();
  private refreshOnActivate(): void {
    if (this.active && this.view.route === 'root') this.controller?.load();
  }
  aboutToAppear(): void {
    this.alive=true;
    const context=this.getUIContext().getHostContext();
    if(this.store===undefined||context===undefined)return;
    const platform = currentPlatform();
    const store: WrongQuestionStore=this.store;
    const ports: CallbackWrongQuestionNotebookPorts=new CallbackWrongQuestionNotebookPorts(
      (camera: boolean): Promise<string|null>=>pickWrongQuestionImage(context,platform,camera),
      (path: string): Promise<void>=>removeWrongQuestionImage(context,platform,path),
      (): void=>{if(this.alive&&this.controller!==undefined){this.view=this.controller.snapshot();this.onSubpage(this.view.route!=='root');}},
      (folderId: number,count: number): Promise<string[]>=>this.planReviewTask(store,folderId,count),
      (): void=>this.reviewTask?.cancel()
    );
    this.controller=new WrongQuestionNotebookController(this.store,ports);
    this.onBindBack((): boolean=>this.goBack());this.controller.load();
  }
  aboutToDisappear(): void {this.alive=false;this.analysisTask?.cancel();this.reviewRequest++;this.controller?.cancelSmartReview();this.controller?.close();this.onBindBack(undefined);this.onSubpage(false);}
  private async generateAnalysis(): Promise<void> {
    if(this.view.busy||this.generatingAnalysis||this.view.question===undefined)return;
    this.generatingAnalysis=true;
    try {
      const task: WrongQuestionAnalysisTask = createWrongQuestionAnalysisTask();
      this.analysisTask=task;
      await this.controller?.generateAnalysis((question: WrongQuestion): Promise<string>=>task.generate({title:question.title,content:question.content,answer:question.answer,notes:question.notes}));
    } catch(error) {if(this.alive)this.dialogError=(error as Error).message;}
    finally {if(this.alive){this.generatingAnalysis=false;this.analysisTask=undefined;}}
  }
  private async beginFocusedStudy(): Promise<void> {
    if(this.startingStudy||this.view.busy||this.view.question===undefined||this.controller===undefined)return;
    this.startingStudy=true;this.dialogError='';
    try {
      if(!await this.controller.flushContent()||!await this.controller.flushNotes()||!await this.controller.flushAnswer())throw new Error('当前编辑内容保存失败，请重试后再开始专项学习');
      if(!this.alive)return;
      const question: WrongQuestion | undefined = this.controller.snapshot().question;
      if(question===undefined)throw new Error('当前题目不可用，请重新打开');
      const started: boolean = await this.onStudy(question,question.analysis||'');
      if(this.alive){if(started)this.closeDialog();else this.dialogError='专项学习未启动，请检查学伴连接、工具调用设置或当前任务状态。';}
    } catch(error) {if(this.alive)this.dialogError=(error as Error).message;}
    finally {if(this.alive)this.startingStudy=false;}
  }
  private async planReviewTask(store: WrongQuestionStore,folderId: number,count: number): Promise<string[]> {
    this.reviewTask?.cancel();const task: WrongQuestionReviewTask=createWrongQuestionReviewTask(store);this.reviewTask=task;
    try{return await task.plan(folderId,count);}finally{if(this.reviewTask===task)this.reviewTask=undefined;}
  }
  private goBack(): boolean {
    if(this.startingStudy)return true;
    if(this.imagePath){this.imagePath='';return true;}
    if(this.dialog){this.closeDialog();return true;}
    if(this.view.confirmAnswer){this.controller?.cancelPeek();return true;}
    return this.controller?.back()||false;
  }
  private change(): void {this.controller?.changed();}
  private manageFolder(id: number,name: string): void {this.dialogFolder=id;this.folderName=name;this.dialogError='';this.dialog='rename';}
  private openDialog(type: string): void {this.dialogError='';this.dialog=type;}
  private closeDialog(): void {
    if(this.dialog==='review'){this.reviewRequest++;this.controller?.cancelSmartReview();}
    this.dialog='';this.dialogError='';this.controller?.cancelPeek();
  }
  private showImage(path: string): void {
    this.answerInputController.stopEditing();this.getUIContext().getFocusController().clearFocus();this.imagePath=path;
  }
  private openPagePicker(): void {this.pageInput=this.view.reviewPage.toString();this.openDialog('page');}
  private openReviewPicker(): void {
    if(this.view.busy||!this.view.questions.length)return;
    this.reviewCount=this.view.questions.length.toString();this.reviewFallback=false;this.openDialog('review');
  }
  private selectedReviewCount(): number {
    const count: number=Number(this.reviewCount.trim());
    if(!/^\d+$/.test(this.reviewCount.trim())||!Number.isInteger(count)||count<1||count>this.view.questions.length){
      this.dialogError='请输入 1 至 '+this.view.questions.length.toString()+' 的整数题量';return 0;
    }
    return count;
  }
  private async beginSmartReview(): Promise<void> {
    const count: number=this.selectedReviewCount();if(!count)return;
    const request: number=++this.reviewRequest;
    this.dialogError='';this.reviewFallback=false;
    const success: boolean|undefined=await this.controller?.startSmartReview(count);
    if(!this.alive||this.dialog!=='review'||request!==this.reviewRequest)return;
    if(success){this.dialog='';this.detailScroller.scrollTo({xOffset:0,yOffset:0});}
    else {this.dialogError=this.controller?.snapshot().error||'智能回顾生成失败，请重试。';this.reviewFallback=true;this.controller?.clearError();}
  }
  private async beginLocalReview(): Promise<void> {
    const count: number=this.selectedReviewCount();if(!count)return;
    const request: number=++this.reviewRequest;
    const success: boolean|undefined=await this.controller?.startReview(count);
    if(!this.alive||this.dialog!=='review'||request!==this.reviewRequest)return;
    if(success){this.dialog='';this.dialogError='';this.detailScroller.scrollTo({xOffset:0,yOffset:0});}
    else {this.dialogError=this.controller?.snapshot().error||'本地回顾启动失败，请重试。';this.controller?.clearError();}
  }
  private requestQuestionDelete(id: string): void {
    if(this.view.busy)return;
    const question: WrongQuestion|undefined=this.view.questions.find((q: WrongQuestion): boolean=>q.id===id);
    if(question===undefined)return;
    this.dialogQuestion=id;this.dialogQuestionTitle=question.title;this.openDialog('delete-question');
  }
  private async changeReviewPage(page: number): Promise<boolean> {
    const previous: number=this.view.reviewPage;
    this.answerInputController.stopEditing();
    const success: boolean|undefined=await this.controller?.jumpReview(page);
    if(success&&page!==previous)this.detailScroller.scrollTo({xOffset:0,yOffset:0});
    return success===true;
  }
  private nextQuestion(): void {this.changeReviewPage(this.view.reviewPage+1);}
  private finishRound(reason: string): void {
    this.answerInputController.stopEditing();this.getUIContext().getFocusController().clearFocus();this.controller?.finishReview(reason);
  }
  private async acceptDialog(): Promise<void> {
    if(this.dialog==='study'){await this.beginFocusedStudy();return;}
    if(this.dialog==='review'){await this.beginSmartReview();return;}
    let success: boolean|undefined=false;
    if(this.dialog==='new'||this.dialog==='rename') {
      this.dialogError=wrongQuestionFolderNameError(this.folderName);if(this.dialogError)return;
    }
    if(this.dialog==='page') {
      const page: number=Number(this.pageInput.trim());
      if(!/^\d+$/.test(this.pageInput.trim())||!Number.isInteger(page)||page<1||page>this.view.reviewTotal){
        this.dialogError='请输入 1 至 '+this.view.reviewTotal.toString()+' 的页码';return;
      }
      success=await this.changeReviewPage(page);
    }
    if(this.dialog==='new')success=await this.controller?.createFolder(this.folderName);
    if(this.dialog==='rename')success=await this.controller?.renameFolder(this.dialogFolder,this.folderName);
    if(this.dialog==='delete')success=await this.controller?.deleteFolder(this.dialogFolder);
    if(this.dialog==='delete-question')success=await this.controller?.deleteQuestion(this.dialogQuestion);
    if(this.dialog==='clear')success=await this.controller?.clearFolders();
    if(success){this.dialog='';this.dialogError='';}
    else {this.dialogError=this.controller?.snapshot().error||'操作未完成，请重试';this.controller?.clearError();}
  }
  @Builder
  action(label: string,callback: () => void) {
    Button(label,{type:ButtonType.Normal}).height(36).fontSize(12).fontColor(StudyColors.forest)
      .backgroundColor('#EBEEE3').borderRadius(11).enabled(!this.view.busy).onClick(callback)
  }
  @Builder
  header(root: boolean) {
    Row({space:10}) {
      if(!root) {this.action('‹ 返回',()=>{if(this.view.reviewing)this.finishRound('exit');else this.goBack();})}
      Text(root?'错题本':this.view.route==='summary'?'回顾总结':this.view.route==='chaoxing'?'学习通错题':this.view.route==='create'?'录入错题':this.view.route==='detail'?(this.view.reviewing?'错题回顾':'错题练习'):this.view.folder?.name||'错题夹')
        .fontSize(21).fontWeight(FontWeight.Medium).fontColor(StudyColors.ink).layoutWeight(1).maxLines(2)
      if(root) {
        IconButton({icon:$r('app.media.icon_import_ai'),iconSize:28,label:'从学习通读取错题',isEnabled:!this.view.busy,onAction:()=>{this.controller?.openChaoxing();}})
        IconButton({icon:$r('app.media.icon_plus'),label:'新建错题夹',isEnabled:!this.view.busy,onAction:()=>{this.folderName='';this.openDialog('new');}})
        IconButton({icon:$r('app.media.icon_trash_red'),label:'清空所有错题夹',isEnabled:!this.view.busy,onAction:()=>{this.openDialog('clear');}})
      }
      if(!root&&this.view.route==='folder') {
        Button('回顾',{type:ButtonType.Normal}).height(36).fontSize(14).fontColor(StudyColors.forest)
          .backgroundColor(StudyColors.lime).borderRadius(11).enabled(!this.view.busy&&this.view.questions.length>0)
          .onClick(()=>{this.openReviewPicker();})
      }
    }.width('100%').padding({left:20,right:20,top:12,bottom:12})
  }
  @Builder
  rootContent() {
    Row() {
      TextInput({text:this.view.folderSearch,placeholder:'搜索错题夹名称'})
        .onChange((text: string)=>{this.controller?.changeFolderSearch(text);})
        .width('100%').accessibilityText('搜索错题夹名称')
    }.width('100%').padding({left:20,right:20,bottom:12})
    Scroll() {
      Column({space:12}) {
        ForEach(this.view.filteredFolders,(folder: WrongQuestionFolder)=>{
          WrongQuestionFolderCard({folderId:folder.id,name:folder.name,count:folder.count,source:folder.source,busy:this.view.busy,
            onOpen:(id: number)=>{this.controller?.openFolder(id);},
            onRename:(id: number,name: string)=>{this.manageFolder(id,name);},
            onDelete:(id: number)=>{this.dialogFolder=id;this.openDialog('delete');}})
        },(folder: WrongQuestionFolder): string=>JSON.stringify(folder))
        if(!this.view.filteredFolders.length) {Text(this.view.folderSearch.trim()?'没有匹配的错题夹。':'还没有错题夹，点击右上角 ＋ 创建科目。').fontSize(14).fontColor(StudyColors.muted).padding({top:38,bottom:38})}

        Column() {}.height(24).width('100%').id('ai-wrong-question-placeholder')
      }.width('100%').justifyContent(FlexAlign.Start).padding({left:20,right:20,bottom:24})
    }.width('100%').layoutWeight(1).align(Alignment.Top).scrollBar(BarState.Off)
  }
  @Builder
  folderContent() {
      Row({space:8}) {
        WrongQuestionSortControl({timeType:this.view.folder?.sortType||'lastAnsweredAt',ascending:this.view.folder?.ascending!==false,busy:this.view.busy,
          onSelectTime:(type: string)=>{this.controller?.saveSort(type,this.view.folder?.ascending!==false);},
          onToggleDirection:()=>{this.controller?.toggleSortDirection();}})
        Blank()
        IconButton({icon:$r('app.media.icon_plus'),label:'新增错题',isEnabled:!this.view.busy,onAction:()=>{this.controller?.beginCreate();}})
      }.width('100%').padding({left:20,right:20,bottom:12})
      Row() {
        TextInput({text:this.view.questionSearch,placeholder:'搜索标题或题干文字'})
          .onChange((text: string)=>{this.controller?.changeQuestionSearch(text);})
          .width('100%').accessibilityText('搜索标题或题干文字')
      }.width('100%').padding({left:20,right:20,bottom:12})
      Scroll() {
        Column({space:10}) {
          ForEach(this.view.filteredQuestions,(question: WrongQuestion)=>{
            WrongQuestionCard({question,timeType:this.view.folder?.sortType||'lastAnsweredAt',busy:this.view.busy,
              onOpen:()=>{this.controller?.openQuestion(question.id);},onDelete:(id: string)=>{this.requestQuestionDelete(id);}})
          },(question: WrongQuestion): string=>question.id+':'+(this.view.folder?.sortType||'lastAnsweredAt')+':'+question.lastAnsweredAt+':'+question.lastWrongAt)
          if(!this.view.filteredQuestions.length) {Text(this.view.questionSearch.trim()?'没有匹配的错题。':'这个错题夹还没有题目。').fontSize(14).fontColor(StudyColors.muted).padding(32)}
        }.width('100%').justifyContent(FlexAlign.Start).padding({left:20,right:20,bottom:20})
      }.width('100%').layoutWeight(1).align(Alignment.Top).scrollBar(BarState.Off)
  }
  @Builder
  draftImages() {
    ForEach(this.view.draftImages,(path: string)=>{
      Row({space:8}) {
        Image(path).width(100).height(80).objectFit(ImageFit.Contain)
        this.action('移除',()=>{this.controller?.removeDraftImage(path,false);})
      }.width('100%')
    },(path: string): string=>path)
  }
  @Builder
  createContent() {
    Scroll() {
      Column({space:14}) {
        TextInput({text:this.view.draftTitle,placeholder:'题目标题（必填）'}).onChange((value: string)=>{if(this.controller){this.controller.draftTitle=value;this.change();}})
        TextArea({text:this.view.draftText,placeholder:'题目文字，可与图片组合，也可只上传图片'}).height(140).onChange((value: string)=>{if(this.controller){this.controller.draftText=value;this.change();}})
        Row({space:12}) {
          this.action('拍照录入',()=>{this.controller?.pick(true,false);})
          this.action('从相册选择',()=>{this.controller?.pick(false,false);})
          Text(this.view.draftImages.length.toString()+'/8').fontSize(11).fontColor(StudyColors.muted)
        }.width('100%')
        this.draftImages()
        TextArea({text:this.view.draftAnswer,placeholder:'参考答案（可暂留空）'}).height(110).onChange((value: string)=>{if(this.controller){this.controller.draftAnswer=value;this.change();}})
        TextArea({text:this.view.draftNotes,placeholder:'备注（可暂留空）'}).height(110).onChange((value: string)=>{if(this.controller){this.controller.draftNotes=value;this.change();}})
        this.action('保存错题',()=>{this.controller?.saveDraft();})
      }.width('100%').padding({left:20,right:20,bottom:24}).enabled(!this.view.busy)
    }.width('100%').layoutWeight(1).scrollBar(BarState.Off)
  }
  @Builder
  contentEditor(target: string) {
    WrongQuestionContentEditor({content:(target==='question'?this.view.questionEdit:this.view.referenceEdit)||{text:'',images:[]},
      status:(target==='question'?this.view.questionSaveStatus:this.view.referenceSaveStatus)||'',busy:this.view.busy,
      onText:(text: string)=>{this.controller?.changeContentText(target,text);},onFlush:()=>{this.controller?.flushContent();},
      onPick:(camera: boolean,replace: string)=>{this.controller?.pickContentImage(target,camera,replace);},
      onRemove:(path: string)=>{this.controller?.removeContentImage(target,path);},onImage:(path: string)=>{this.showImage(path);}})
  }
  @Builder
  summaryContent() {
    Column({space:20}) {
      Text(this.view.reviewReason==='completed'?'本轮全部完成':this.view.reviewReason==='exit'?'本轮已结束':'本轮已提交')
        .fontSize(24).fontWeight(FontWeight.Bold).fontColor(StudyColors.ink)
      Text('做题时间：'+Math.floor((this.view.reviewElapsedMs||0)/60000).toString()+' 分 '+Math.floor(((this.view.reviewElapsedMs||0)%60000)/1000).toString()+' 秒')
        .fontSize(18).fontColor(StudyColors.ink)
      Text('已批改 '+this.view.reviewDone.toString()+' / '+this.view.reviewTotal.toString()+' 题').fontSize(18).fontColor(StudyColors.ink)
      Text('正确率：'+(this.view.reviewDone?((this.view.reviewCorrect||0)*100/this.view.reviewDone).toFixed(1)+'%':'暂无（尚未批改）'))
        .fontSize(22).fontColor(StudyColors.forest)
      Text('正确率仅统计本轮已批改题目，未批改的提交与草稿不计入。').fontSize(14).fontColor(StudyColors.muted)
      this.action('返回错题夹',()=>{this.controller?.back();})
    }.width('100%').layoutWeight(1).padding(24).alignItems(HorizontalAlign.Start).justifyContent(FlexAlign.Start)
  }
  @Builder
  detailContent() {
    Scroll(this.detailScroller) {
      Column({space:20}) {
        if(this.view.question!==undefined) {
          Text(this.view.question.title).fontSize(23).fontWeight(FontWeight.Bold).fontColor(StudyColors.ink).width('100%')
          if(!this.view.reviewing) {this.action('编辑题目',()=>{this.controller?.editContent('question');})}
          if(this.view.questionEditing&&!this.view.reviewing) {this.contentEditor('question')}
          else {WrongQuestionContentView({content:this.view.question.content,onImage:(path: string)=>{this.showImage(path);}})}
          if(!this.view.reviewing) {
          WrongQuestionDisclosure({title:'上次答错',expanded:this.view.lastAnswerOpen,busy:this.view.busy,onToggle:()=>{this.controller?.requestLastAnswer();}})
          if(this.view.lastAnswerOpen) {
            if(this.view.lastAnswer!==undefined) {WrongQuestionContentView({content:this.view.lastAnswer,onImage:(path: string)=>{this.showImage(path);}})}
            else {Text('尚无上次答错记录').fontSize(14).fontColor(StudyColors.muted).width('100%')}
          }
          }
          WrongQuestionNotesEditor({text:this.view.notesText,status:this.view.notesStatus,editing:this.view.notesEditing,expanded:this.view.notesOpen,busy:this.view.busy,
            onToggle:()=>{this.controller?.toggleNotes();},onEdit:()=>{this.controller?.editNotes();},
            onText:(text: string)=>{this.controller?.changeNotes(text);},onFlush:()=>{this.controller?.flushNotes();}})
          WrongQuestionNotesEditor({title:'答案',text:this.view.fullAnswerText||'',status:this.view.fullAnswerStatus||'',editing:this.view.fullAnswerEditing===true,expanded:this.view.answerOpen,busy:this.view.busy,
            onToggle:()=>{this.controller?.requestAnswer();},onEdit:()=>{this.controller?.editFullAnswer();},
            onText:(text: string)=>{this.controller?.changeFullAnswer(text);},onFlush:()=>{this.controller?.flushFullAnswer();}})
          if(this.view.answerOpen&&this.view.question.answerImages.length) {
            WrongQuestionContentView({content:{text:'',images:this.view.question.answerImages},onImage:(path: string)=>{this.showImage(path);}})
          }
          if(this.view.answerOpen&&!this.view.question.analysis?.trim()&&!this.view.fullAnswerEditing) {
            Text('完整答案未生成，可补生成或手动编辑。').fontSize(14).fontColor(StudyColors.muted)
            this.action(this.generatingAnalysis?'正在补生成答案…':'补生成答案',()=>{this.generateAnalysis();})
          }
          Button('专项学习',{type:ButtonType.Normal}).height(36).fontSize(13).fontColor(StudyColors.forest)
            .backgroundColor('#EBEEE3').borderRadius(12).enabled(!this.view.busy&&!this.startingStudy)
            .onClick(()=>{this.openDialog('study');})
          if(this.dialogError&&!this.dialog) {Text(this.dialogError).fontSize(13).fontColor(StudyColors.orange).width('100%')}
        }
      }.width('100%').alignItems(HorizontalAlign.Start).padding({left:20,right:20,top:4,bottom:22})
    }.width('100%').layoutWeight(1).scrollBar(BarState.Off)
    if(this.view.reviewing) {
      Row({space:8}) {
        Button(this.view.reviewPage.toString()+'/'+this.view.reviewTotal.toString(),{type:ButtonType.Normal})
          .height(40).constraintSize({minWidth:72}).fontSize(14).fontColor(StudyColors.forest).backgroundColor(StudyColors.surface)
          .border({width:1,color:StudyColors.line}).borderRadius(13).enabled(!this.view.busy).accessibilityText('选择回顾页码').onClick(()=>{this.openPagePicker();})
        Blank()
        Button('上一题',{type:ButtonType.Normal}).height(40).fontSize(14).fontColor(StudyColors.forest).backgroundColor('#EBEEE3').borderRadius(13)
          .enabled(!this.view.busy&&this.view.reviewPage>1).onClick(()=>{this.changeReviewPage(this.view.reviewPage-1);})
        Button('下一题',{type:ButtonType.Normal}).height(40).fontSize(14).fontColor(StudyColors.forest).backgroundColor('#EBEEE3').borderRadius(13)
          .enabled(!this.view.busy&&this.view.reviewPage<this.view.reviewTotal).onClick(()=>{this.nextQuestion();})
      }.width('100%').padding({left:20,right:20,top:6,bottom:6})
    }
    if(this.view.reviewing) {
      this.action('提交本轮',()=>{this.finishRound('submitted');})
    }
    if(this.view.reviewing&&this.view.graded) {
      Text('本题本轮已批改，可查看答案或切换其他题目。').fontSize(14).fontColor(StudyColors.forest).padding(16).width('100%')
    } else {
    WrongQuestionAnswerPanel({text:this.view.answerText,images:this.view.answerImages,expanded:this.view.expandedInput,busy:this.view.busy,
      saveStatus:this.view.answerSaveStatus,onFlush:()=>{this.controller?.flushAnswer();},
      canGrade:this.view.canGrade,nextVisible:false,gradeResult:this.view.gradeResult,inputController:this.answerInputController,
      onText:(text: string)=>{this.controller?.changeAnswer(text);},
      onExpand:()=>{if(this.controller){this.controller.expandedInput=!this.controller.expandedInput;this.change();}},
      onPick:(camera: boolean)=>{this.answerInputController.stopEditing();this.controller?.pick(camera,true);},onRemove:(path: string)=>{this.controller?.removeDraftImage(path,true);},
      onSubmit:()=>{this.answerInputController.stopEditing();this.controller?.submit();},onOpenGrading:()=>{this.answerInputController.stopEditing();this.controller?.openGrading();},
      onNext:()=>{this.nextQuestion();}})
    }
  }
  @Builder
  confirmation() {
    Column({space:18}) {
      Text(this.view.confirmAnswer?'当前未回答问题，是否展开'+(this.view.peekTarget==='lastAnswer'?'上次答错':'答案'):this.dialog==='study'?'开始专项学习？':this.dialog==='review'?'选择回顾题量':this.dialog==='delete-question'?'删除这道错题？':this.dialog==='page'?'跳转到题目':this.dialog==='new'?'新建错题夹':this.dialog==='rename'?'重命名错题夹':this.dialog==='clear'?'清空所有错题夹？':'删除这个错题夹？')
        .fontSize(19).fontWeight(FontWeight.Medium).fontColor(StudyColors.ink)
      if(this.dialog==='study') {
        Text('将新建深度学习对话，把本题文字和已保存的答案发送给当前学伴模型，围绕相关知识点开始学习。原有对话保留。').fontSize(14).fontColor(StudyColors.muted).lineHeight(22)
      } else if(this.dialog==='review') {
        Column({space:8}) {
          Text('本夹共 '+this.view.questions.length.toString()+' 道错题，默认回顾全部。').fontSize(14).fontColor(StudyColors.muted)
          TextInput({text:this.reviewCount,placeholder:'1 至 '+this.view.questions.length.toString()}).type(InputType.Number)
            .enabled(!this.view.busy).onChange((value: string)=>{this.reviewCount=value;this.dialogError='';this.reviewFallback=false;})
          if(this.view.busy) {Text('正在由智能助手制定回顾计划…').fontSize(13).fontColor(StudyColors.forest)}
          if(this.dialogError) {Text(this.dialogError).fontSize(13).fontColor(StudyColors.orange).width('100%')}
          if(this.reviewFallback) {
            Button('按本地 SM-2 顺序回顾',{type:ButtonType.Normal}).height(40).fontSize(13).fontColor(StudyColors.forest)
              .backgroundColor('#EBEEE3').borderRadius(11).enabled(!this.view.busy).onClick(()=>{this.beginLocalReview();})
          }
        }.width('100%').alignItems(HorizontalAlign.Start)
      } else if(this.dialog==='new'||this.dialog==='rename') {
        Column({space:6}) {
          TextInput({text:this.folderName,placeholder:'科目名称'}).enabled(!this.view.busy).onChange((value: string)=>{this.folderName=value;this.dialogError='';})
          if(this.dialogError) {Text(this.dialogError).fontSize(12).fontColor(StudyColors.orange).width('100%')}
        }.width('100%').alignItems(HorizontalAlign.Start)
      } else if(this.dialog==='page') {
        Column({space:6}) {
          TextInput({text:this.pageInput,placeholder:'1 至 '+this.view.reviewTotal.toString()}).type(InputType.Number)
            .enabled(!this.view.busy).onChange((value: string)=>{this.pageInput=value;this.dialogError='';})
          if(this.dialogError) {Text(this.dialogError).fontSize(12).fontColor(StudyColors.orange).width('100%')}
        }.width('100%').alignItems(HorizontalAlign.Start)
      } else if(this.dialog==='delete-question') {
        Text(this.dialogQuestionTitle).fontSize(16).fontColor(StudyColors.ink).width('100%').maxLines(3)
        Text('将永久删除这道错题、全部答题记录及本地图片副本，无法恢复。其他错题和相册原图不受影响。')
          .fontSize(14).fontColor(StudyColors.orange).lineHeight(22)
      } else if(!this.view.confirmAnswer) {
        Text('将永久删除'+(this.dialog==='clear'?'所有错题夹（包括学习通错题夹）':'该错题夹')+'及其中的错题、答题记录和本地图片，无法恢复。')
          .fontSize(14).fontColor(StudyColors.orange).lineHeight(22)
      }
      if(this.dialogError&&this.dialog!=='new'&&this.dialog!=='rename'&&this.dialog!=='page'&&this.dialog!=='review') {Text(this.dialogError).fontSize(12).fontColor(StudyColors.orange).width('100%')}
      Row({space:16}) {
        Button('取消',{type:ButtonType.Normal}).height(36).fontSize(12).fontColor(StudyColors.forest)
          .backgroundColor('#EBEEE3').borderRadius(11).enabled(!this.startingStudy&&(!this.view.busy||this.dialog==='review')).onClick(()=>{this.closeDialog();})
        this.action(this.dialog==='review'?'开始智能回顾':this.dialog==='study'?(this.startingStudy?'正在开启…':'确认并开始'):'确认',()=>{if(this.view.confirmAnswer)this.controller?.confirmPeek();else this.acceptDialog();})
      }.width('100%').justifyContent(FlexAlign.End)
    }.width('88%').padding(24).backgroundColor(StudyColors.surface).borderRadius(22)
  }
  build() {
    Stack({alignContent:Alignment.Center}) {
      Column() {
        this.header(true)
        if(this.view.route==='root'&&this.view.error&&!this.dialog) {
          Text(this.view.error).fontSize(12).fontColor(StudyColors.orange).padding({left:20,right:20,bottom:10}).width('100%')
        }
        this.rootContent()
      }.width('100%').height('100%').backgroundColor(StudyColors.paper)
        .hitTestBehavior(this.view.route==='root'?HitTestMode.Default:HitTestMode.None)
        .accessibilityLevel(this.view.route==='root'?'auto':'no-hide-descendants')
      if(this.view.route!=='root') {
        Column() {
          this.header(false)
          if(this.view.error&&!this.dialog) {
            Text(this.view.error).fontSize(12).fontColor(StudyColors.orange).padding({left:20,right:20,bottom:10}).width('100%')
          }
          if(this.view.route==='folder') {this.folderContent()}
          else if(this.view.route==='create') {this.createContent()}
          else if(this.view.route==='summary') {this.summaryContent()}
          else if(this.view.route==='chaoxing'&&this.store!==undefined) {
            ChaoxingWrongQuestionsScreen({store:this.store,onBusy:(busy: boolean)=>{this.controller?.setExternalBusy(busy);}}).layoutWeight(1)
          } else {this.detailContent()}
        }.width('100%').height('100%').backgroundColor(StudyColors.paper).hitTestBehavior(HitTestMode.Default)
          .transition(this.view.route==='folder'||this.view.route==='chaoxing' ?
            TransitionEffect.move(TransitionEdge.END).animation({duration:260,curve:Curve.EaseOut}) : TransitionEffect.IDENTITY)
      }
      if(this.view.gradingOpen&&this.view.question!==undefined&&this.view.submittedAnswer!==undefined) {
        Column() {}.width('100%').height('100%').backgroundColor('#66000000').onClick(()=>{this.controller?.closeGrading();})
        WrongQuestionGradingPanel({submitted:this.view.submittedAnswer,referenceAnswer:this.view.question.answer,referenceImages:this.view.question.answerImages,
          busy:this.view.busy,result:this.view.gradeResult,reviewing:this.view.reviewing&&this.view.reviewPage<this.view.reviewTotal,error:this.view.error,
          onClose:()=>{this.controller?.closeGrading();},onGrade:(correct: boolean)=>{this.controller?.grade(correct);},
          onNext:()=>{this.nextQuestion();},onImage:(path: string)=>{this.showImage(path);}}).align(Alignment.Bottom)
      }
      if(this.dialog||this.view.confirmAnswer) {
        Column() {}.width('100%').height('100%').backgroundColor('#66000000').onClick(()=>{})
        this.confirmation()
      }
      if(this.imagePath) {
        WrongQuestionImageViewer({path:this.imagePath,onClose:()=>{this.imagePath='';}}).zIndex(1000)
      }
    }.width('100%').height('100%').clip(true)
  }
}
