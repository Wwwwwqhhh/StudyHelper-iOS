
import { StudyColors } from '../theme/StudyTheme';

@Component
export struct StudyBadge {
  @Prop label: string = '';
  @Prop fillColor: string = '';

  build() {
    Text(this.label)
      .fontSize(10)
      .fontWeight(FontWeight.Medium)
      .fontColor(StudyColors.forest)
      .padding({ left: 9, right: 9, top: 5, bottom: 5 })
      .backgroundColor(this.fillColor)
      .borderRadius(6)
  }
}
