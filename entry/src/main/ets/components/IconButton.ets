
import { StudyColors } from '../theme/StudyTheme';

@Component
export struct IconButton {
  @Prop icon: Resource = $r('app.media.icon_plus');
  @Prop iconRotation: number = 0;
  rotationDuration: number = 0;
  @Prop label: string = '';
  iconSize: number = 20;
  @Prop isEnabled: boolean = true;
  onAction: () => void = () => {};

  build() {
    Button({ type: ButtonType.Normal }) {
      Image(this.icon)
        .width(this.iconSize)
        .height(this.iconSize)
        .rotate({ angle: this.iconRotation })
        .animation({ duration: this.rotationDuration, curve: Curve.EaseInOut })
    }
    .width(42)
    .height(42)
    .backgroundColor(StudyColors.surface)
    .border({ width: 1, color: StudyColors.line })
    .borderRadius(15)
    .accessibilityText(this.label)
    .enabled(this.isEnabled)
    .onClick(() => this.onAction())
  }
}
