
import { StudyColors } from '../theme/StudyTheme';

@Component
export struct EmptyState {
  @Prop title: string = '';
  @Prop description: string = '';

  build() {
    Column({ space: 12 }) {
      Image($r('app.media.icon_mark'))
        .width(48)
        .height(48)
        .opacity(0.55)
      Text(this.title)
        .fontSize(17)
        .fontWeight(FontWeight.Medium)
        .fontColor(StudyColors.ink)
      Text(this.description)
        .fontSize(12)
        .fontColor(StudyColors.muted)
        .textAlign(TextAlign.Center)
    }
    .width('100%')
    .padding({ top: 45, bottom: 45, left: 16, right: 16 })
  }
}
