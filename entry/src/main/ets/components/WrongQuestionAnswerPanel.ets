import { StudyColors } from '../theme/StudyTheme';
import { IconButton } from './IconButton';
@Component
export struct WrongQuestionAnswerPanel {
  @Prop text: string = '';
  @Prop images: string[] = [];
  @Prop expanded: boolean = false;
  @Prop busy: boolean = false;
  @Prop canGrade: boolean = false;
  @Prop nextVisible: boolean = false;
  @Prop gradeResult: string = '';
  @Prop saveStatus: string = '';
  @State private imageMenuOpen: boolean = false;
  inputController: TextAreaController = new TextAreaController();
  onText: (text: string) => void = () => {};
  onFlush: () => void = () => {};
  onExpand: () => void = () => {};
  onPick: (camera: boolean) => void = () => {};
  onRemove: (path: string) => void = () => {};
  onSubmit: () => void = () => {};
  onNext: () => void = () => {};
  onOpenGrading: () => void = () => {};
  @Builder
  smallButton(label: string,action: () => void) {
    Button(label,{type:ButtonType.Normal}).height(32).fontSize(12).fontColor(StudyColors.forest)
      .backgroundColor('#EBEEE3').borderRadius(10).enabled(!this.busy).onClick(action)
  }
  @Builder
  imageActions() {
    Menu() {
      MenuItem({content:'拍照'}).contentFont({size:14}).onClick(()=>{this.imageMenuOpen=false;this.onPick(true);})
      MenuItem({content:'从相册选择'}).contentFont({size:14}).onClick(()=>{this.imageMenuOpen=false;this.onPick(false);})
    }
  }
  build() {
    Column({space:6}) {
      Row({space:8}) {
        Text('回答').fontSize(13).fontColor(StudyColors.ink)
        Blank()
        if(this.saveStatus) {Text(this.saveStatus==='error'?'草稿保存失败，点此重试':this.saveStatus==='saving'?'保存草稿中…':'草稿已保存')
          .fontSize(10).fontColor(this.saveStatus==='error'?StudyColors.orange:StudyColors.muted).maxLines(1).onClick(this.onFlush)}
        if(this.canGrade) {Text('已提交，待批改').fontSize(11).fontColor(StudyColors.forest)}
        else if(this.gradeResult) {Text(this.gradeResult==='correct'?'✓ 已标记正确':'× 已标记错误').fontSize(11).fontColor(this.gradeResult==='correct'?StudyColors.forest:StudyColors.orange)}
        IconButton({icon:$r('app.media.icon_arrow'),iconRotation:this.expanded?180:0,label:this.expanded?'折叠回原状':'展开至半屏',isEnabled:!this.busy,onAction:this.onExpand})
      }.width('100%')
      if(this.images.length) {
        Scroll() {
          Row({space:8}) {
            ForEach(this.images,(path: string)=>{
              Stack({alignContent:Alignment.TopEnd}) {
                Image(path).width(58).height(52).objectFit(ImageFit.Contain)
                Button('×').width(24).height(24).fontSize(14).backgroundColor(StudyColors.forest)
                  .accessibilityText('移除回答图片').enabled(!this.busy).onClick(()=>this.onRemove(path))
              }
            },(path: string): string=>path)
          }
        }.scrollable(ScrollDirection.Horizontal).width('100%').height(54)
      }
      TextArea({text:this.text,placeholder:'写下你的解题过程，也可以上传回答图片…',controller:this.inputController})
        .fontSize(14).backgroundColor(StudyColors.paper).borderRadius(10).width('100%').layoutWeight(1)
        .enabled(!this.busy).onChange((value: string)=>this.onText(value)).onBlur(this.onFlush)
      Row({space:8}) {
        if(this.canGrade) {this.smallButton('核对答案',this.onOpenGrading)}
        Blank()
        Button({type:ButtonType.Normal}) {
          Image($r('app.media.icon_plus')).width(20).height(20)
        }.width(42).height(42).padding(0).backgroundColor(StudyColors.surface)
          .border({width:1,color:StudyColors.line}).borderRadius(15).clip(true)
          .accessibilityText('添加回答图片').enabled(!this.busy)
          .onClick(()=>{this.imageMenuOpen=!this.imageMenuOpen;})
          .bindMenu(this.imageMenuOpen,this.imageActions,{placement:Placement.TopRight,onDisappear:()=>{this.imageMenuOpen=false;}})
        if(this.nextVisible) {this.smallButton('下一题',this.onNext)}
        else {
          Button(this.busy?'处理中…':'提交',{type:ButtonType.Normal}).height(42).fontSize(13).fontColor('#FFFFFF')
            .backgroundColor(StudyColors.forest).borderRadius(15).enabled(!this.busy).onClick(this.onSubmit)
        }
      }.width('100%')
    }.width('100%').height(this.expanded?'50%':this.images.length?232:174)
    .padding({left:16,right:16,top:10,bottom:10}).backgroundColor(StudyColors.surface)
    .border({width:{top:1},color:StudyColors.line})
  }
}
