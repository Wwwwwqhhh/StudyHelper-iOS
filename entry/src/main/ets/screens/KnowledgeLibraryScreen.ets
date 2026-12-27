import { common } from '@kit.AbilityKit';
import { currentPlatform } from '../services/CurrentPlatform';
import { StudyColors } from '../theme/StudyTheme';
import { CourseScheduleEntry } from '../models/CourseImportModels';
import { KnowledgeCourse, KnowledgeDocument, KnowledgePage, KnowledgeFormat, isKnowledgeVisual } from '../models/KnowledgeModels';
import { KnowledgeStore } from '../services/KnowledgeStore';
import { KnowledgeCitation } from '../services/KnowledgeCitations';
import { initializeKnowledgeLibrary, getKnowledgeRecoveryNotice } from '../services/NativeKnowledgeLibrary';
import { getAIStorageContext } from '../services/AIStartupService';
import { KnowledgePickedFile, pickKnowledgeFiles, saveKnowledgeFile, readKnowledgeFile, removeKnowledgeFile, decodeKnowledgeText, finishKnowledgeFile } from '../services/NativeKnowledgeFiles';
import { KnowledgePdfPane } from '../components/KnowledgePdfPane';
import { MarkdownMessage } from '../components/MarkdownMessage';
import { IconButton } from '../components/IconButton';
import { knowledgeFormat } from '../services/KnowledgeFilePolicy';

interface ImportStatus { id: string; title: string; status: string; }
interface KnowledgeParseResult { pages: KnowledgePage[]; warning: string; }
@Component
export struct KnowledgeLibraryScreen {
  @Prop courseEntries: CourseScheduleEntry[] = [];
  citation: KnowledgeCitation | undefined = undefined;
  onClose: () => void = () => {};
  onBackHandler: (handler: (() => boolean) | undefined) => void = () => {};
  @State private courses: KnowledgeCourse[] = [];
  @State private documents: KnowledgeDocument[] = [];
  @State private courseId: string = '';
  @State private courseName: string = '';
  @State private search: string = '';
  @State private folderSearch: string = '';
  @State private notice: string = '';
  @State private importingCourses: boolean = false;
  @State private confirmingCourseImport: boolean = false;
  @State private folderDeleteMode: boolean = false;
  @State private pendingFolderDelete: string = '';
  @State private removingFolder: boolean = false;
  @State private busy: boolean = false;
  @State private statuses: ImportStatus[] = [];
  @State private menuId: string = '';
  @State private deleteId: string = '';
  @State private viewing: boolean = false;
  @State private viewTitle: string = '';
  @State private viewText: string = '';
  @State private viewContextMode: boolean = false;
  @State private viewExcerpt: string = '';
  @State private viewLocation: string = '';
  @State private viewBase64: string = '';
  @State private viewFormat: KnowledgeFormat = 'pdf';
  @State private viewPage: number = 1;
  @State private parseBase64: string = '';
  @State private parseFormat: KnowledgeFormat = 'pdf';
  private context: common.Context | undefined = undefined;
  private store: KnowledgeStore | undefined = undefined;
  private alive: boolean = true;
  private generation: number = 0;
  private viewGeneration: number = 0;
  private citationDocument: KnowledgeDocument | undefined = undefined;
  private parseResolve: ((pages: KnowledgePage[], warning: string) => void) | undefined = undefined;
  private parseReject: ((error: Error) => void) | undefined = undefined;

  aboutToAppear(): void {
    this.alive=true;
    this.onBackHandler(()=>this.back());
    const context=getContext(this) as common.Context;
    this.context=getAIStorageContext(context);
    initializeKnowledgeLibrary(this.context).then(async (store: KnowledgeStore)=>{


      if(!this.alive)return;this.store=store;await this.reload();
      this.notice=getKnowledgeRecoveryNotice();


      if(this.citation!==undefined)await this.openCitation(this.citation);
    }).catch((error: Error)=>{if(this.alive)this.notice='资料库读取失败：'+error.message;});
  }
  aboutToDisappear(): void {this.alive=false;this.cancel();this.onBackHandler(undefined);}
  private async reload(generation: number=this.generation): Promise<void> {


    if(this.store===undefined)return;
    const courses=await this.store.listCourses();const documents=await this.store.listDocuments();


    if(this.alive && generation===this.generation){this.courses=courses;this.documents=documents;}
  }
  private cancel(): void {
    this.generation++;this.busy=false;
    this.parseReject?.(new Error('已取消导入，原有资料继续可用'));
    this.parseResolve=undefined;this.parseReject=undefined;this.parseBase64='';
    this.statuses=this.statuses.map((item:ImportStatus):ImportStatus=>({id:item.id,title:item.title,status:item.status==='待处理' || item.status==='处理中'?'已取消，可重新导入':item.status}));
    const generation: number=this.generation;


    if(this.alive)this.reload(generation).catch(()=>{if(this.alive && generation===this.generation)this.notice='已取消，读取已完成资料失败，请重新进入课程';});
  }
  private back(): boolean {


    if(this.viewing){this.viewGeneration++;this.viewing=false;this.viewBase64='';if(this.citation!==undefined)this.onClose();return true;}
    if(this.busy){this.cancel();this.notice='已取消本次未发布的资料';return true;}
    if(this.courseId){this.courseId='';this.folderSearch='';this.statuses=[];this.menuId='';this.deleteId='';return true;}
    if (this.confirmingCourseImport) { this.confirmingCourseImport = false; return true; }
    if (this.removingFolder) return true;
    if (this.pendingFolderDelete) { this.pendingFolderDelete = ''; return true; }
    if (this.folderDeleteMode) { this.folderDeleteMode = false; return true; }
    this.onClose();return true;
  }
  private async importScheduleFolders(): Promise<void> {
    if (this.store === undefined || this.importingCourses) return;
    if (this.courseEntries.length === 0) {
      this.notice = '课表中暂无课程，请先导入课表。';
      return;
    }
    this.importingCourses = true;
    try {
      const added: number = await this.store.syncScheduleCourses(this.courseEntries, true);
      await this.reload();
      if (this.alive) this.notice = added > 0 ? '已补全 ' + added + ' 个课程文件夹。' : '课表中的课程文件夹已齐全。';
    } catch (error) {
      if (this.alive) this.notice = '导入课程文件夹失败：' + (error as Error).message;
    } finally {
      if (this.alive) this.importingCourses = false;
    }
  }
  private visualPages(base64: string, format: KnowledgeFormat): Promise<KnowledgeParseResult> {
    return new Promise((resolve,reject)=>{
      this.parseResolve=(pages: KnowledgePage[], warning: string)=>resolve({ pages, warning });
      this.parseReject=reject;
      this.parseFormat=format;
      this.parseBase64=base64;
    });
  }
  private parsed(pages: KnowledgePage[],error: string,warning: string = ''): void {
    const resolve=this.parseResolve;const reject=this.parseReject;
    this.parseResolve=undefined;this.parseReject=undefined;this.parseBase64='';


    if(error)reject?.(new Error(error));else resolve?.(pages,warning);
  }
  private async importFiles(replace?: KnowledgeDocument): Promise<void> {


    if(this.context===undefined || this.store===undefined || this.busy)return;
    const context=this.context;const store=this.store;
    const generation=++this.generation;const courseId=replace?.courseId ?? this.courseId;const courseName=replace?.courseName ?? this.courseName;
    this.busy=true;this.notice='';
    try {
      const files: KnowledgePickedFile[]=await pickKnowledgeFiles(context,currentPlatform());


      if(generation!==this.generation || !this.alive)return;


      if(replace!==undefined && files.length>1)throw new Error('替换时只能选择一份文件，旧资料未改变');
      this.statuses=files.map((file: KnowledgePickedFile,index: number): ImportStatus=>({id:String(index),title:file.name,status:'待处理'}));
      for(let index=0;index<files.length;index++){


        if(generation!==this.generation || !this.alive)break;
        let path: string='';let published: boolean=false;
        const file=files[index];
        this.statuses=this.statuses.map((item: ImportStatus,i: number): ImportStatus=>({id:item.id,title:item.title,status:i===index?'处理中':item.status}));
        try {
          path=await saveKnowledgeFile(context,file);


          if(generation!==this.generation || !this.alive)throw new Error('已取消导入');
          const format: KnowledgeFormat=knowledgeFormat(file.name) as KnowledgeFormat;
          const visual: boolean=isKnowledgeVisual(format);
          const parsed: KnowledgeParseResult=visual ? await this.visualPages(file.base64,format) : {pages:[],warning:''};
          const text: string=visual ? parsed.pages.map((page: KnowledgePage): string=>page.text).join('\n\n').trim() : decodeKnowledgeText(file.base64);
          if(generation!==this.generation || !this.alive)throw new Error('已取消导入');
          await store.importDocument({courseId,courseName,title:file.name,format,source:'personal',text,pages:parsed.pages,filePath:path,replaceId:replace?.id},()=>generation!==this.generation || !this.alive);
          published=true;
          await finishKnowledgeFile(path,context.filesDir).catch(()=>{if(this.alive && generation===this.generation)this.notice='资料可使用，导入恢复记录将在下次启动时整理';});


          if(this.alive && generation===this.generation){
            this.statuses=this.statuses.map((item: ImportStatus,i: number): ImportStatus=>({id:item.id,title:item.title,status:i===index?(text?'可使用':'仅可查看原件'):item.status}));
            if (parsed.warning) this.notice=parsed.warning;
          }
        }catch(error){


          if(this.alive && generation===this.generation)this.statuses=this.statuses.map((item: ImportStatus,i: number): ImportStatus=>({id:item.id,title:item.title,status:i===index?'失败：'+(error as Error).message:item.status}));
        }finally {if(path && !published)await removeKnowledgeFile(path,context.filesDir).catch(()=>{if(this.alive && generation===this.generation)this.notice='未发布的临时原件清理失败，请重试';});}
      }


      if(generation===this.generation && this.alive)await this.reload(generation);
    }catch(error){if(generation===this.generation && this.alive)throw error as Error;}
    finally {if(generation===this.generation && this.alive)this.busy=false;}
  }
  private async openDocument(document: KnowledgeDocument,page: number=1): Promise<void> {
    const generation: number=++this.viewGeneration;
    this.viewTitle=document.title;this.viewLocation=page>1?'从引用所在的第 '+page+' 页开始':'完整原文';
    this.viewFormat=document.format;
    this.viewText=document.text;this.viewExcerpt='';this.viewPage=page;this.viewBase64='';this.viewing=true;
    this.citationDocument=undefined;this.viewContextMode=false;
    if(isKnowledgeVisual(document.format) && document.filePath && this.context!==undefined){
      try {const base64=await readKnowledgeFile(document.filePath,this.context.filesDir);if(this.alive && this.viewing && generation===this.viewGeneration)this.viewBase64=base64;}
      catch(_error){if(this.alive && this.viewing && generation===this.viewGeneration)this.notice='原件无法读取，保留文字正文';}
    }
  }
  private async openCitation(citation: KnowledgeCitation): Promise<void> {
    const generation: number=++this.viewGeneration;
    const document=await this.store?.getDocument(citation.documentId,citation.revisionId);


    if(!this.alive || generation!==this.viewGeneration)return;
    const current=await this.store?.getDocument(citation.documentId);


    if(!this.alive || generation!==this.viewGeneration)return;
    // A citation opens a saved excerpt only. Original files (including PDF)
    // are opened only after the user explicitly requests the full document.
    this.citationDocument=document;this.viewContextMode=document!==undefined;
    this.viewTitle=citation.title;this.viewText='';this.viewBase64='';this.viewing=true;
    this.viewPage=citation.page ?? 1;
    this.viewExcerpt=document!==undefined && citation.excerpt.length>320?citation.excerpt.slice(0,320)+'…':citation.excerpt;
    this.viewLocation='原资料已删除或版本不可用；以下为回答时保存的摘录';


    if(document!==undefined)this.viewLocation=citation.heading || (citation.page?'第 '+citation.page+' 页':'引用原文');


    if(current!==undefined && current.revisionId!==citation.revisionId)this.viewLocation='原资料已更新，以下为引用时版本 · '+this.viewLocation;
  }
  private async showFullDocument(): Promise<void> {
    const document: KnowledgeDocument | undefined=this.citationDocument;


    if(document!==undefined && this.viewing && this.viewContextMode)await this.openDocument(document,this.viewPage);
  }
  private async toggle(document: KnowledgeDocument): Promise<void> {
    try{await this.store?.setEnabled(document.id,!document.enabled);this.menuId='';await this.reload();}
    catch(error){this.notice=(error as Error).message;}
  }
  private async remove(id: string): Promise<void> {
    try{


      if(this.store===undefined || this.context===undefined)return;
      const paths: string[]=await this.store.removeDocument(id);
      this.deleteId='';this.menuId='';
      await this.reload();


      if (await this.cleanupFiles(paths)) this.notice='资料已从知识库删除，部分本机原件清理失败';
    }
    catch(error){this.notice=(error as Error).message;}
  }
  private async cleanupFiles(paths: string[]): Promise<boolean> {
    const root: string = this.context?.filesDir ?? '';
    let failed: boolean = false;
    for (const path of paths) {
      await removeKnowledgeFile(path, root).catch(() => { failed = true; });
    }
    return failed;
  }
  private async removeFolder(id: string): Promise<void> {
    if (this.store === undefined || this.removingFolder) return;
    this.removingFolder = true;
    try {
      const paths: string[] = await this.store.removeCourse(id);
      this.pendingFolderDelete = '';
      await this.reload();
      const cleanupFailed: boolean = await this.cleanupFiles(paths);
      this.notice = cleanupFailed ? '文件夹已删除，部分本机原件清理失败。' : '课程文件夹已删除。';
    } catch (error) {
      this.notice = '删除课程文件夹失败：' + (error as Error).message;
    } finally {
      this.removingFolder = false;
    }
  }
  @Builder
  header(page: string) {
    Row({space:12}){
      Button('返回').fontColor(StudyColors.forest).backgroundColor('#E9EDDF').onClick(()=>this.back())
      Text(page === 'document' ? this.viewTitle : page === 'folder' ? this.courseName : '课程知识库')
        .fontSize(22).fontWeight(FontWeight.Bold).fontColor(StudyColors.ink).maxLines(2).layoutWeight(1)
      if (page === 'library') {
        IconButton({ icon: this.folderDeleteMode ? $r('app.media.icon_close') : $r('app.media.icon_trash_red'),
          label: this.folderDeleteMode ? '退出删除模式' : '删除课程文件夹',
          isEnabled: !this.importingCourses && !this.removingFolder, onAction: () => {
            this.folderDeleteMode = !this.folderDeleteMode;
            this.confirmingCourseImport = false;
            this.pendingFolderDelete = '';
          } })
        IconButton({ icon: $r('app.media.icon_import'), iconSize: 26, label: '从课表导入课程文件夹',
          isEnabled: !this.importingCourses && !this.folderDeleteMode, onAction: () => { this.confirmingCourseImport = true; } })
      } else if (page === 'folder') {
        Button('+').accessibilityText('导入课程资料').fontSize(24).fontColor(StudyColors.forest)
          .backgroundColor('#E9EDDF').enabled(!this.busy).onClick(() => {
            this.importFiles().catch((error: Error) => { this.notice = error.message; });
          })
      }
    }.width('100%')
  }
  @Builder
  fileAction(icon: Resource, label: string, action: () => void) {
    Button({ type: ButtonType.Normal }) {
      Image(icon).width(18).height(18)
    }.width(36).height(36).backgroundColor('#E9EDDF').borderRadius(11)
      .accessibilityText(label).enabled(!this.busy).onClick(action)
  }
  @Builder
  fileRow(document: KnowledgeDocument) {
    Column({space:8}){
      Row({space:8}){
        Column({space:5}){
          Text(document.title).fontSize(15).fontColor(StudyColors.ink).maxLines(2)
          Text(document.format.toUpperCase()+' · '+(!document.text.trim()?'仅可查看原件':document.source==='builtin'?'内置教学样例':'个人资料'))
            .fontSize(11).fontColor(StudyColors.muted)
        }.alignItems(HorizontalAlign.Start).layoutWeight(1).onClick(()=>{this.openDocument(document);})
        if (document.source === 'personal') {
          Button('⋯').width(32).height(36).accessibilityText('管理 '+document.title)
            .backgroundColor(StudyColors.surface).fontColor(StudyColors.ink).enabled(!this.busy)
            .onClick(()=>{this.menuId=this.menuId===document.id?'':document.id;this.deleteId='';})
        }
        if (document.text.trim()) {
          this.fileAction(document.enabled ? $r('app.media.icon_pause') : $r('app.media.icon_play'),
            (document.enabled ? '暂停使用 ' : '启用 ') + document.title, () => { this.toggle(document); })
        } else { Blank().width(36) }
        this.fileAction($r('app.media.icon_trash_red'), '删除 ' + document.title, () => {
          this.menuId = ''; this.deleteId = document.id;
        })
      }.width('100%')
      if(this.menuId===document.id && document.source==='personal'){
        Button('替换').fontColor(StudyColors.forest).backgroundColor('#E9EDDF').borderRadius(12).enabled(!this.busy).onClick(()=>{
          this.menuId='';this.importFiles(document).catch((error:Error)=>{this.notice=error.message;});
        })
      }


      if(this.deleteId===document.id){
        Text('删除后不再用于新回答；历史回答保留原摘录。确认删除？').fontSize(12).fontColor(StudyColors.muted)
        Row({space:12}){Button('取消').fontColor(StudyColors.forest).backgroundColor('#E9EDDF').borderRadius(12).onClick(()=>{this.deleteId='';});Button('确认删除').fontColor(StudyColors.orange).backgroundColor('#FAEBE1').borderRadius(12).onClick(()=>{this.remove(document.id);})}
      }
    }.padding(14).width('100%').alignItems(HorizontalAlign.Start).backgroundColor(StudyColors.surface).borderRadius(14)
  }
  @Builder
  courseRow(course: KnowledgeCourse) {
    Column({ space: 8 }) {
      Button({ type: ButtonType.Normal }) {
        Row({ space: 12 }) {
          Text(course.name).fontSize(16).fontColor(StudyColors.ink).layoutWeight(1)
          Text(course.enabledCount+' 份可使用').fontSize(12).fontColor(StudyColors.muted)
          Image(this.folderDeleteMode ? $r('app.media.icon_trash_red') : $r('app.media.icon_arrow')).width(18).height(18)
        }.padding(18).width('100%')
      }.width('100%').backgroundColor(StudyColors.surface).borderRadius(14).enabled(!this.removingFolder)
        .accessibilityText(this.folderDeleteMode ? '删除 '+course.name : course.name+'，'+course.enabledCount+' 份可使用')
        .onClick(() => {
          if (this.folderDeleteMode) {
            this.pendingFolderDelete = course.id;
            return;
          }
          this.courseName=course.name;this.folderSearch='';this.statuses=[];this.notice='';this.courseId=course.id;
        })
      if (this.folderDeleteMode && this.pendingFolderDelete === course.id) {
        Column({ space: 8 }) {
          Text('删除「'+course.name+'」及其中的 '+course.documentCount+' 份资料？').fontSize(13).fontColor(StudyColors.ink)
          Row({ space: 10 }) {
            Button('取消').backgroundColor('#E9EDDF').fontColor(StudyColors.forest).enabled(!this.removingFolder)
              .onClick(() => { this.pendingFolderDelete = ''; })
            Button('确认删除').backgroundColor('#FAEBE1').fontColor(StudyColors.orange).enabled(!this.removingFolder)
              .onClick(() => { this.removeFolder(course.id); })
          }
        }.padding({ left: 16, right: 16, bottom: 10 }).alignItems(HorizontalAlign.Start).width('100%')
      }
    }.width('100%')
  }
  @Builder
  libraryContent() {
    Column({space:16}){
      this.header('library')
      if(this.notice && !this.courseId){Text(this.notice).fontSize(12).fontColor(StudyColors.muted).width('100%')}
      TextInput({placeholder:'搜索课程',text:this.search}).width('100%').fontColor(StudyColors.ink).backgroundColor(StudyColors.surface).borderRadius(12).onChange((value:string)=>{this.search=value;})
      Scroll(){
        Column({space:10}){
          if(this.courses.length===0){Text('点击右上角，从课表补全课程文件夹。').fontColor(StudyColors.muted).padding({top:12})}
          ForEach(this.courses.filter((course:KnowledgeCourse):boolean=>course.name.toLowerCase().includes(this.search.toLowerCase())),(course:KnowledgeCourse)=>{
            this.courseRow(course)
          },(course:KnowledgeCourse):string=>course.id+':'+course.enabledCount+':'+course.documentCount)
        }.width('100%').alignItems(HorizontalAlign.Start)
      }.layoutWeight(1).width('100%').align(Alignment.TopStart)
    }.padding(24).width('100%').height('100%').alignItems(HorizontalAlign.Start).backgroundColor(StudyColors.paper)
      .hitTestBehavior(this.courseId || this.viewing || this.confirmingCourseImport ? HitTestMode.None : HitTestMode.Default)
      .accessibilityLevel(this.courseId || this.viewing || this.confirmingCourseImport ? 'no-hide-descendants' : 'auto')
  }
  @Builder
  folderContent() {
    Column({space:16}){
      this.header('folder')
      if(this.notice){Text(this.notice).fontSize(12).fontColor(StudyColors.muted).width('100%')}
      TextInput({placeholder:'搜索课程资料',text:this.folderSearch}).width('100%').fontColor(StudyColors.ink).backgroundColor(StudyColors.surface).borderRadius(12).onChange((value:string)=>{this.folderSearch=value;})
      Scroll(){
        Column({space:10}){
          if(!this.busy && !this.documents.some((document:KnowledgeDocument):boolean=>document.courseId===this.courseId)){
            Text('还没有课程资料，点击 + 导入。').fontColor(StudyColors.muted).padding({top:12})
          }
          ForEach(this.statuses,(item:ImportStatus)=>{Text(item.title+' · '+item.status).fontSize(12).fontColor(StudyColors.muted).padding(10).width('100%')},(item:ImportStatus):string=>item.id+':'+item.status)
          if(this.busy){Button('取消未完成导入').fontColor(StudyColors.forest).backgroundColor('#E9EDDF').borderRadius(12).onClick(()=>{this.cancel();this.notice='已取消，已完成的资料保留';})}
          ForEach(this.documents.filter((document:KnowledgeDocument):boolean=>document.courseId===this.courseId && document.title.toLowerCase().includes(this.folderSearch.toLowerCase())),(document:KnowledgeDocument)=>{this.fileRow(document)},(document:KnowledgeDocument):string=>document.id+document.revisionId+String(document.enabled))
        }.width('100%').alignItems(HorizontalAlign.Start)
      }.layoutWeight(1).width('100%').align(Alignment.TopStart)
    }.padding(24).width('100%').height('100%').alignItems(HorizontalAlign.Start).backgroundColor(StudyColors.paper)
      .hitTestBehavior(this.viewing ? HitTestMode.None : HitTestMode.Default)
      .accessibilityLevel(this.viewing ? 'no-hide-descendants' : 'auto')
      .transition(TransitionEffect.asymmetric(
        TransitionEffect.move(TransitionEdge.END).animation({ duration: 260, curve: Curve.EaseOut }),
        TransitionEffect.move(TransitionEdge.END).animation({ duration: 220, curve: Curve.EaseIn })))
  }
  @Builder
  documentContent() {
    Column({space:16}){
      this.header('document')
      if(this.notice){Text(this.notice).fontSize(12).fontColor(StudyColors.muted).width('100%')}
      Text(this.viewLocation).fontSize(12).fontColor(StudyColors.muted).width('100%')
      if(this.viewContextMode){Button('显示全文').fontColor(StudyColors.forest).backgroundColor('#E9EDDF').borderRadius(12).onClick(()=>{this.showFullDocument();})}
      if(this.viewExcerpt){Scroll(){Text(this.viewExcerpt).fontSize(14).lineHeight(23).fontColor(StudyColors.ink).padding(14).width('100%')}.width('100%').align(Alignment.TopStart).constraintSize({maxHeight:180}).backgroundColor('#E9EDDF').borderRadius(12)}
      if(this.viewBase64){
        KnowledgePdfPane({format:this.viewFormat,extract:false,base64:this.viewBase64,page:this.viewPage,
          onParsed:(_pages:KnowledgePage[],error:string)=>{if(error)this.notice=error;}}).layoutWeight(1)
      } else if(!this.viewContextMode && this.viewText){
        Scroll(){MarkdownMessage({text:this.viewText,embedded:true}).width('100%').padding(12)}.layoutWeight(1).width('100%').align(Alignment.TopStart)
      }
    }.padding(24).width('100%').height('100%').alignItems(HorizontalAlign.Start).backgroundColor(StudyColors.paper)
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      this.libraryContent()
      if (this.courseId) this.folderContent()
      if (this.parseBase64) {
        KnowledgePdfPane({format:this.parseFormat,base64:this.parseBase64,
          onParsed:(pages:KnowledgePage[],error:string,warning?:string)=>{this.parsed(pages,error,warning);}}).width('100%').height(1)
      }
      if (this.viewing) this.documentContent()
      if (this.confirmingCourseImport) {
        Stack({ alignContent: Alignment.Center }) {
          Column().width('100%').height('100%').backgroundColor('#66000000')
            .onClick(() => { this.confirmingCourseImport = false; })
          Column({ space: 12 }) {
            Text('从课表补全课程文件夹？').fontSize(18).fontWeight(FontWeight.Medium).fontColor(StudyColors.ink)
            Text('只创建缺少的文件夹，保留已有资料。').fontSize(14).fontColor(StudyColors.muted)
            Row({ space: 10 }) {
              Button('取消').backgroundColor('#E9EDDF').fontColor(StudyColors.forest)
                .onClick(() => { this.confirmingCourseImport = false; })
              Button('确认导入').backgroundColor(StudyColors.forest).fontColor(Color.White).onClick(() => {
                this.confirmingCourseImport = false;
                this.importScheduleFolders();
              })
            }.width('100%').justifyContent(FlexAlign.End)
          }.width('88%').constraintSize({ maxWidth: 400 }).padding(22).alignItems(HorizontalAlign.Start)
            .backgroundColor(StudyColors.surface).borderRadius(20)
        }.width('100%').height('100%').hitTestBehavior(HitTestMode.Default)
          .transition(TransitionEffect.OPACITY.animation({ duration: 160, curve: Curve.EaseOut }))
      }
    }.width('100%').height('100%').clip(true)
  }
}
