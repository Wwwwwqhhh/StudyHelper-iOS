import { StudyColors } from '../theme/StudyTheme';
import { WrongQuestionContent } from '../models/WrongQuestionModels';
import { WrongQuestionContentView } from './WrongQuestionContentView';


@Component
export struct WrongQuestionGradingPanel {
  @Prop submitted: WrongQuestionContent = {text:'',images:[]};
  @Prop referenceAnswer: string = '';
  @Prop referenceImages: string[] = [];
  @Prop busy: boolean = false;
  @Prop result: string = '';
  @Prop reviewing: boolean = false;
  @Prop error: string = '';
  onClose: () => void = () => {};
  onGrade: (correct: boolean) => void = () => {};
  onNext: () => void = () => {};
  onImage: (path: string) => void = () => {};
  build() {
    Column({space:12}) {
      Row({space:12}) {
        Column({space:5}) {
          Text(this.result?'批改结果已保存':'回答已提交').fontSize(20).fontWeight(FontWeight.Bold).fontColor(StudyColors.ink)
          Text(this.result?(this.result==='correct'?'✓ 已标记为正确':'× 已标记为错误'):'请对照答案，自行判断本次回答')
            .fontSize(13).fontColor(this.result==='wrong'?StudyColors.orange:StudyColors.forest)
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        Button('×',{type:ButtonType.Normal}).width(42).height(42).fontSize(25).borderRadius(15)
          .backgroundColor(StudyColors.paper).fontColor(StudyColors.forest).accessibilityText('关闭答案对照面板')
          .enabled(!this.busy).onClick(this.onClose)
      }.width('100%')
      if(this.error) {Text(this.error).fontSize(12).fontColor(StudyColors.orange).width('100%')}
      Scroll() {
        Column({space:14}) {
          Text('我的回答').fontSize(14).fontWeight(FontWeight.Medium).fontColor(StudyColors.forest)
          WrongQuestionContentView({content:this.submitted,onImage:this.onImage})
          Divider().color(StudyColors.line)
          Text('参考答案').fontSize(14).fontWeight(FontWeight.Medium).fontColor(StudyColors.forest)
          WrongQuestionContentView({content:{text:this.referenceAnswer||(this.referenceImages.length?'':'尚未填写参考答案'),images:this.referenceImages},onImage:this.onImage})
        }.width('100%').alignItems(HorizontalAlign.Start).padding({top:4,bottom:8})
      }.width('100%').layoutWeight(1).scrollBar(BarState.Auto)
      if(!this.result) {
        Row({space:12}) {
          Button('✓ 正确',{type:ButtonType.Normal}).layoutWeight(1).height(46).borderRadius(15)
            .fontSize(16).fontColor('#FFFFFF').backgroundColor(StudyColors.forest).enabled(!this.busy).onClick(()=>this.onGrade(true))
          Button('× 错误',{type:ButtonType.Normal}).layoutWeight(1).height(46).borderRadius(15)
            .fontSize(16).fontColor('#FFFFFF').backgroundColor(StudyColors.orange).enabled(!this.busy).onClick(()=>this.onGrade(false))
        }.width('100%')
      } else {
        Button(this.reviewing?'下一题':'完成',{type:ButtonType.Normal}).width('100%').height(46).borderRadius(15)
          .fontSize(16).fontColor('#FFFFFF').backgroundColor(StudyColors.forest).enabled(!this.busy)
          .onClick(()=>{if(this.reviewing)this.onNext();else this.onClose();})
      }
    }.width('100%').height('50%').padding(20).backgroundColor(StudyColors.surface)
      .borderRadius({topLeft:24,topRight:24,bottomLeft:0,bottomRight:0})
  }
}
