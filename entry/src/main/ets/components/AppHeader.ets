
import { StudyColors } from '../theme/StudyTheme';
import { IconButton } from './IconButton';

@Component
export struct AppHeader {
  @Prop settingsOpen: boolean = false;
  onSettings: () => void = () => {};

  build() {
    Row({ space: 9 }) {
      Image($r('app.media.icon_mark'))
        .width(28)
        .height(28)
      Text('课间学伴')
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .fontColor(StudyColors.ink)
      Blank()
      IconButton({
        icon: $r('app.media.icon_settings'),
        iconRotation: this.settingsOpen ? 180 : 0,
        rotationDuration: 360,
        label: '设置',
        onAction: () => this.onSettings()
      })
        .id('app-settings')
    }
    .width('100%')
    .height(58)
    .padding({ left: 18, right: 18 })
  }
}
