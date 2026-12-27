import { WrongQuestion, wrongQuestionShortTitle, wrongQuestionTime } from '../models/WrongQuestionModels';
import { StudyColors } from '../theme/StudyTheme';
@Component
export struct WrongQuestionCard {
  @Prop question: WrongQuestion;
  @Prop timeType: string = 'lastAnsweredAt';
  @Prop busy: boolean = false;
  @State private menuOpen: boolean = false;
  onOpen: () => void = () => {};
  onDelete: (id: string) => void = () => {};
  private timeLabel(): string {return this.timeType==='uploadedAt'?'上传时间':this.timeType==='lastWrongAt'?'上次做错时间':'上次做题时间';}
  private timeValue(): string {
    const value: number|null=this.timeType==='uploadedAt'?this.question.uploadedAt:this.timeType==='lastWrongAt'?this.question.lastWrongAt:this.question.lastAnsweredAt;
    return value===null?(this.timeType==='lastWrongAt'?'尚无做错记录':'尚未作答'):wrongQuestionTime(value);
  }
  @Builder
  questionMenu() {
    Menu() {
      MenuItem({content:'删除',startIcon:$r('app.media.icon_trash_red')}).contentFont({size:14}).contentFontColor(StudyColors.orange)
        .onClick(()=>{this.menuOpen=false;this.onDelete(this.question.id);})
    }
  }
  build() {
      Row({space:6}) {
        Column({space:8}) {
          Text(wrongQuestionShortTitle(this.question.title)).fontSize(16).fontColor(StudyColors.ink).maxLines(1)
          Text(this.timeLabel()+'：'+this.timeValue()).fontSize(11).fontColor(StudyColors.muted).maxLines(2)
          if(!this.question.analysis?.trim()) {Text('答案待补生成').fontSize(11).fontColor(StudyColors.orange)}
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        Button({type:ButtonType.Normal}) {
          Image($r('app.media.icon_more_vertical')).width(21).height(21)
        }.width(42).height(42).padding(0).backgroundColor(StudyColors.surface)
          .border({width:1,color:StudyColors.line}).borderRadius(15).clip(true)
          .accessibilityText(this.question.title+'，更多操作').enabled(!this.busy)
          .onTouch((event: TouchEvent)=>{event.stopPropagation();})
          .onClick(()=>{this.menuOpen=!this.menuOpen;})
          .bindMenu(this.menuOpen,this.questionMenu,{placement:Placement.BottomRight,onDisappear:()=>{this.menuOpen=false;}})
        Text('›').fontSize(23).fontColor(StudyColors.muted)
      }.width('100%').padding(16)
    .constraintSize({minHeight:84}).backgroundColor(StudyColors.surface).borderRadius(16).enabled(!this.busy)
    .accessibilityText(this.question.title+'，'+this.timeLabel()+'，'+this.timeValue()).onClick(this.onOpen)
  }
}
