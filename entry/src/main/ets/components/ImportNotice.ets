
import { StudyColors } from '../theme/StudyTheme';

@Component
export struct ImportNotice {
  @Prop title: string = '导入提示';
  @Prop message: string = '';
  onClose: () => void = () => {};

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column().width('100%').height('100%').backgroundColor('#8820332B').onClick(this.onClose)
      Column({ space: 18 }) {
        Row() {
          Text(this.title).fontSize(21).fontWeight(FontWeight.Bold).fontColor(StudyColors.ink).layoutWeight(1)
          Button('关闭').id('course-notice-close').fontSize(12).height(34)
            .backgroundColor('#E9EDDF').fontColor(StudyColors.forest).onClick(this.onClose)
        }.width('100%')
        Scroll() {
          Text(this.message).id('course-notice-message').fontSize(13).lineHeight(23)
            .fontColor(StudyColors.ink).width('100%')
        }.width('100%').constraintSize({ maxHeight: '55%' }).align(Alignment.Top)
        Button('知道了').id('course-notice-confirm').width('100%').height(44)
          .backgroundColor(StudyColors.forest).fontColor('#FFFDF8').onClick(this.onClose)
      }
      .width('88%')
      .padding(22)
      .backgroundColor(StudyColors.paper)
      .borderRadius(22)
    }.width('100%').height('100%')
  }
}
