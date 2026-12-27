
import { StudyColors } from '../theme/StudyTheme';

@Component
export struct DeletionConfirmation {
  @Prop title: string = '';
  @Prop description: string = '';
  @Prop confirmLabel: string = '删除';
  onCancel: () => void = () => {};
  onConfirm: () => void = () => {};

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#8820332B')
        .onClick(this.onCancel)
      Column({ space: 20 }) {
        Text(this.title)
          .fontSize(22)
          .fontWeight(FontWeight.Bold)
          .fontColor(StudyColors.ink)
        Text(this.description)
          .fontSize(13)
          .fontColor(StudyColors.muted)
          .lineHeight(21)
        Row({ space: 12 }) {
          Button('取消', { type: ButtonType.Normal })
            .id('cancel-deletion')
            .layoutWeight(1)
            .height(46)
            .borderRadius(14)
            .fontColor(StudyColors.forest)
            .backgroundColor('#EBEEE1')
            .onClick(this.onCancel)
          Button(this.confirmLabel, { type: ButtonType.Normal })
            .id('confirm-deletion')
            .layoutWeight(1)
            .height(46)
            .borderRadius(14)
            .fontColor('#FFFDF8')
            .backgroundColor(StudyColors.orange)
            .onClick(this.onConfirm)
        }
        .width('100%')
      }
      .width('88%')
      .padding(24)
      .alignItems(HorizontalAlign.Start)
      .backgroundColor(StudyColors.paper)
      .borderRadius(24)
    }
    .width('100%')
    .height('100%')
  }
}
