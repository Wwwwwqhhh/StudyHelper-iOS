
import { StudyColors } from '../theme/StudyTheme';

@Component
export struct TaskCompletionDialog {
  @Prop busy: boolean = false;
  @Link score: string;
  onCancel: () => void = () => {};
  onGrade: () => void = () => {};

  build() {
    Stack({alignContent:Alignment.Center}) {
      Column().width('100%').height('100%').backgroundColor('#8820332B')
        .onClick(() => { if (!this.busy) this.onCancel(); })
      Column({space:18}) {
        Text('给这次完成，记个分数')
          .fontSize(22).fontWeight(FontWeight.Bold).fontColor(StudyColors.ink)
        Text('得分可填写 0 或更高的数值。也可以暂不评分，之后在编辑页补填。')
          .fontSize(13).lineHeight(22).fontColor(StudyColors.muted)
          TextInput({placeholder:'填写得分',text:this.score}).id('task-completion-score')
            .height(48).fontSize(16).backgroundColor('#EBEEE1').borderRadius(12)
            .maxLength(12).enabled(!this.busy).onChange((value: string) => { this.score=value; })
        Row({space:12}) {
          Button('暂不评分').id('task-completion-cancel')
            .height(46).layoutWeight(1).fontColor(StudyColors.forest).backgroundColor('#EBEEE1')
            .enabled(!this.busy).onClick(this.onCancel)
          Button('保存得分').id('task-completion-confirm')
            .height(46).layoutWeight(1).fontColor(Color.White).backgroundColor(StudyColors.forest)
            .enabled(!this.busy).onClick(this.onGrade)
        }.width('100%')
      }.width('88%').padding(24).alignItems(HorizontalAlign.Start)
        .backgroundColor(StudyColors.paper).borderRadius(24)
    }.width('100%').height('100%')
  }
}
