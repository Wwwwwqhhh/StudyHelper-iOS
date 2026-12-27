import webview from '@ohos.web.webview';
import { currentPlatform } from '../services/CurrentPlatform';
import { WrongQuestionStore } from '../services/WrongQuestionStore';
import { CHAOXING_WRONG_PAGE_SCRIPT, ChaoxingWrongQuestionService, ChaoxingWrongDetailPage, ChaoxingWrongBatchResult, ChaoxingWrongCourses, CallbackChaoxingWrongSitePort } from '../services/ChaoxingWrongQuestionService';
import { ChaoxingWebSessionReader, CHAOXING_LOGIN_URL, CHAOXING_SPACE_URL } from '../services/ChaoxingWebSession';
import { HomeworkSiteItem, HomeworkSitePage, homeworkSiteUrl, HomeworkSiteError } from '../services/ChaoxingHomeworkService';
import { generateWrongQuestionTitles } from '../services/WrongQuestionTitleNative';
import { downloadChaoxingWrongImage } from '../services/WrongQuestionRemoteImages';
import { removeWrongQuestionImage } from '../services/NativeWrongQuestionImages';
import { MOBILE_WEB_USER_AGENT } from '../services/MobileWebUserAgent';
import { StudyColors } from '../theme/StudyTheme';

@Component
export struct ChaoxingWrongQuestionsScreen {
  store: WrongQuestionStore|undefined = undefined;
  onBusy: (busy: boolean) => void = () => {};
  @State private message: string = '正在加载学习通…';
  @State private busy: boolean = false;
  @State private loginVisible: boolean = false;
  @State private courses: HomeworkSiteItem[] = [];
  @State private selected: string[] = [];
  @State private query: string = '';
  private account: string = '';
  private web: webview.WebviewController = new webview.WebviewController();
  private reader: ChaoxingWebSessionReader|undefined = undefined;
  private service: ChaoxingWrongQuestionService|undefined = undefined;
  private alive: boolean = true;
  private loading: boolean = false;
  private started: boolean = false;
  private initialLoadTimer: number = -1;
  private operation: number = 0;
  @State private initialLoadFailed: boolean = false;
  aboutToDisappear(): void {this.alive=false;this.operation++;this.selected=[];this.stopInitialLoadWait();this.service?.cancel();this.reader?.cancel();this.onBusy(false);}
  private stopInitialLoadWait(): void {
    if(this.initialLoadTimer!==-1)clearTimeout(this.initialLoadTimer);
    this.initialLoadTimer=-1;
  }
  private waitForInitialLoad(): void {
    this.stopInitialLoadWait();if(this.started||!this.alive)return;
    this.initialLoadFailed=false;this.loading=true;
    this.initialLoadTimer=setTimeout(()=>{
      this.initialLoadTimer=-1;
      this.failInitialLoad('学习通页面加载超时，请检查网络后重试加载。');
    },30000);
  }
  private failInitialLoad(message: string): void {
    if(!this.alive||this.started)return;
    this.stopInitialLoadWait();this.loading=false;this.initialLoadFailed=true;this.message=message;
  }
  private retryInitialLoad(): void {
    if(!this.alive||this.busy||this.started)return;
    this.waitForInitialLoad();
    try{this.web.loadUrl(CHAOXING_SPACE_URL);}catch{this.failInitialLoad('未能打开学习通，请重试加载。');}
  }
  private startCoursesAfterLoad(url: string): void {
    if(!this.alive||this.started||this.initialLoadFailed||url==='about:blank')return;
    if(!homeworkSiteUrl(url)){this.failInitialLoad('学习通跳转到了不支持的地址，请重新加载或在设置中完成登录。');return;}
    this.stopInitialLoadWait();this.started=true;this.loadCourses();
  }
  private setBusy(value: boolean): void {this.busy=value;this.onBusy(value);}
  private attachReader(): void {
    this.reader=new ChaoxingWebSessionReader({
      load:(url: string): void=>{this.web.loadUrl(url);},
      evaluate:(script: string): Promise<string>=>this.web.runJavaScript(script),loading:(): boolean=>this.loading,
      cancelled:(): boolean=>!this.alive||this.service?.isCancelled()===true,connected:(_value: boolean): void=>{}
    },true);
  }
  private createService(operation: number=this.operation): ChaoxingWrongQuestionService {
    const context=this.getUIContext().getHostContext();if(context===undefined||this.store===undefined||this.reader===undefined)throw new Error('无法获取本机存储');
    const reader: ChaoxingWebSessionReader=this.reader;
    const port: CallbackChaoxingWrongSitePort=new CallbackChaoxingWrongSitePort(
      (url: string,kind: string): Promise<HomeworkSitePage>=>reader.read(url,kind),
      async(url: string): Promise<ChaoxingWrongDetailPage>=>{
        const page: ChaoxingWrongDetailPage=JSON.parse(await reader.raw(url,'wrong',CHAOXING_WRONG_PAGE_SCRIPT)) as ChaoxingWrongDetailPage;
        // Detail URLs carry course-specific cpi. Account is established from the authenticated
        // learning space, then verified again before downloading and immediately before commit.
        page.account=reader.accountId();return page;
      },
      (message: string): void=>{if(this.alive&&operation===this.operation)this.message=message;}
    );
    return new ChaoxingWrongQuestionService(this.store,port,
      (url: string): Promise<string>=>downloadChaoxingWrongImage(context,url),
      (path: string): Promise<void>=>removeWrongQuestionImage(context,currentPlatform(),path),generateWrongQuestionTitles);
  }
  private showError(error: Error): void {
    if(!this.alive)return;this.message=error.message;
    if(error instanceof HomeworkSiteError&&error.code==='login'){
      this.loginVisible=true;this.web.loadUrl(CHAOXING_LOGIN_URL);
    }
  }
  private async loadCourses(): Promise<void> {
    if(this.busy||this.reader===undefined)return;this.setBusy(true);this.loginVisible=false;this.reader.reset();
    const operation: number=++this.operation;
    try{
      this.service=this.createService(operation);const result: ChaoxingWrongCourses=await this.service.loadCourses();if(!this.alive||operation!==this.operation)return;
      this.account=result.account;this.courses=result.courses;this.selected=result.selected;
      this.message=this.courses.length?'请选择课程，开始后自动检查全部已批改作业。':'当前账号没有可读取课程。';
    }catch(error){if(operation===this.operation)this.showError(error as Error);}
    finally{if(this.alive&&operation===this.operation)this.setBusy(false);}
  }
  private toggle(key: string): void {
    this.selected=this.selected.includes(key)?this.selected.filter((id: string): boolean=>id!==key):this.selected.concat([key]);
  }
  private visibleCourses(): HomeworkSiteItem[] {
    const query: string=this.query.trim().toLowerCase();return this.courses.filter((item: HomeworkSiteItem): boolean=>!query||item.title.toLowerCase().includes(query));
  }
  private async start(): Promise<void> {
    if(this.busy||!this.selected.length)return;this.setBusy(true);this.reader?.reset();
    const operation: number=++this.operation;
    try{
      this.service=this.createService(operation);
      const result: ChaoxingWrongBatchResult=await this.service.run(this.account,this.courses.filter((item: HomeworkSiteItem): boolean=>this.selected.includes(item.key)));
      if(!this.alive||operation!==this.operation)return;
      if(this.alive&&!result.cancelled)this.selected=[];
      if(this.alive)this.message=(result.cancelled?'采集已停止':'采集完成')+' · 新增 '+result.imported.toString()+' 题 · 跳过 '+result.skipped.toString()+' 份 · 失败 '+result.failed.toString()+' 份'+
        (result.pendingTitles?'\n'+result.pendingTitles.toString()+' 题已使用课程/作业/题号保存，可点击“编写题目标题”。':'')+(result.messages.length?'\n'+result.messages.join('\n'):'');

      if(result.needsLogin){this.loginVisible=true;this.web.loadUrl(CHAOXING_LOGIN_URL);}
    }catch(error){if(operation===this.operation)this.showError(error as Error);}
    finally{if(this.alive&&operation===this.operation)this.setBusy(false);}
  }
  private async retryTitles(): Promise<void> {
    if(this.busy)return;this.setBusy(true);
    const operation: number=++this.operation;
    try{this.service=this.createService(operation);const result=await this.service.retryTitles();if(this.alive&&operation===this.operation)this.message='标题已更新 '+result.updated.toString()+' 题，待重试 '+result.pending.toString()+' 题。';}
    catch(error){if(operation===this.operation)this.showError(error as Error);}finally{if(this.alive&&operation===this.operation)this.setBusy(false);}
  }
  private stopCollection(): void {
    this.operation++;this.service?.cancel();this.reader?.cancel();this.setBusy(false);
    this.message='采集已停止，已保存的作业保留，当前作业未标记已读取。';
  }
  @Builder
  courseChooser() {
    Column({space:10}) {
        TextInput({text:this.query,placeholder:'搜索课程名称'}).enabled(!this.busy).onChange((value: string)=>{this.query=value;}).margin({left:16,right:16})
        Row({space:8}) {
          Button(this.busy?'停止采集':'开始采集（'+this.selected.length.toString()+'）').fontSize(12).enabled(this.busy||this.selected.length>0)
            .backgroundColor(StudyColors.forest).fontColor(StudyColors.surface)
            .onClick(()=>{if(this.busy)this.stopCollection();else this.start();})
          Button('刷新课程').fontSize(12).backgroundColor(StudyColors.lime).fontColor(StudyColors.forest)
            .enabled(!this.busy).onClick(()=>{this.loadCourses();})
          Button('编写题目标题').fontSize(12).backgroundColor(StudyColors.lime).fontColor(StudyColors.forest)
            .enabled(!this.busy).onClick(()=>{this.retryTitles();})
        }
        Scroll() {
          Column({space:8}) {
            ForEach(this.visibleCourses(),(item: HomeworkSiteItem)=>{
              Button({type:ButtonType.Normal}) {
                Row({space:10}) {
                  Stack() {
                    Image($r('app.media.icon_check')).width(17).height(17)
                      .opacity(this.selected.includes(item.key) ? 1 : 0)
                  }
                  .width(24).height(24).borderRadius(7)
                  .border({ width: 1, color: this.selected.includes(item.key) ? StudyColors.forest : StudyColors.muted })
                  .backgroundColor(this.selected.includes(item.key) ? StudyColors.lime : StudyColors.surface)
                  .accessibilityLevel('no')
                  Column({space:4}) {
                    Text(item.title).fontSize(15).fontColor(StudyColors.ink).width('100%')
                    Text((item.description||'')+' · 课程/班级 '+item.key).fontSize(11).fontColor(StudyColors.muted).maxLines(3).width('100%')
                  }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                }.padding(12).width('100%')
              }
              .width('100%').borderRadius(14)
              .backgroundColor(this.selected.includes(item.key) ? '#EAF0DF' : StudyColors.surface)
              .accessibilitySelected(this.selected.includes(item.key))
              .enabled(!this.busy).onClick(()=>{this.toggle(item.key);})
            },(item: HomeworkSiteItem)=>item.key)
            if(!this.visibleCourses().length){Text(this.query?'没有匹配的课程':'尚未读取到课程').fontSize(13).fontColor(StudyColors.muted).padding(20)}
          }.width('100%').alignItems(HorizontalAlign.Start).justifyContent(FlexAlign.Start)
        }.layoutWeight(1).width('100%').padding({left:16,right:16})
    }.width('100%').height('100%').backgroundColor(StudyColors.paper)
  }
  @Builder
  siteWeb() {

      Web({src:CHAOXING_SPACE_URL,controller:this.web}).javaScriptAccess(true).domStorageAccess(true)
        .onControllerAttached(()=>{
          this.web.setCustomUserAgent(MOBILE_WEB_USER_AGENT);
          this.attachReader();
          this.waitForInitialLoad();
        })
        .onPageBegin(()=>{if(!this.initialLoadFailed)this.loading=true;}).onPageEnd(event=>{
          if(event===undefined||event.url==='about:blank')return;
          this.loading=false;
          this.startCoursesAfterLoad(event.url);
        })
        .onLoadIntercept(event=>{
          if(event===undefined)return false;const url: string=event.data.getRequestUrl();
          if(/^http:\/\/([a-z0-9-]+\.)*chaoxing\.com(?:\/|$)/i.test(url)){this.web.loadUrl(url.replace(/^http:/i,'https:'));return true;}
          return url!=='about:blank'&&!homeworkSiteUrl(url);
        }).onErrorReceive(event=>{if(event?.request.isMainFrame()){
          if(!this.started){this.failInitialLoad('学习通页面加载失败，请检查网络后重试加载。');return;}
          this.loading=false;this.message='学习通页面加载失败，请检查网络后重试。';
        }})
        .width('100%').height('100%')
  }
  build() {
    Column({space:10}) {
      Text(this.message).fontSize(12).fontColor(StudyColors.forest).width('100%').padding({left:16,right:16}).maxLines(12)
      if(this.initialLoadFailed&&!this.busy){
        Button('重试加载学习通').fontSize(12).backgroundColor(StudyColors.forest).fontColor(Color.White)
          .onClick(()=>this.retryInitialLoad())
      }
      if(this.loginVisible){
        Text('请完成登录或站点验证，随后点击“读取课程”。账号密码仅留在学习通本机网页中。').fontSize(12).fontColor(StudyColors.muted).padding({left:16,right:16})
        Button('读取课程').backgroundColor(StudyColors.forest).fontColor(StudyColors.surface)
          .enabled(!this.busy).onClick(()=>{this.loadCourses();})
      }

      Stack() {
        this.siteWeb()
        if(!this.loginVisible){this.courseChooser()}
      }.width('100%').layoutWeight(1)
    }.width('100%').height('100%').backgroundColor(StudyColors.paper).padding({top:8})
  }
}
