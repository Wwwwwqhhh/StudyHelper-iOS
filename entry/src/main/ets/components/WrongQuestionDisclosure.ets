import { StudyColors } from '../theme/StudyTheme';
@Component
export struct WrongQuestionDisclosure {
  @Prop title: string = '';
  @Prop expanded: boolean = false;
  @Prop busy: boolean = false;
  onToggle: () => void = () => {};
  build() {
    Button({type:ButtonType.Normal}) {
      Row({space:8}) {
        Text(this.title).fontSize(15).fontWeight(FontWeight.Medium).fontColor(StudyColors.forest)
        Image($r('app.media.icon_chevron_down')).width(18).height(18).rotate({angle:this.expanded?180:0})
      }
    }.height(42).padding({left:0,right:6}).borderRadius(10).backgroundColor(Color.Transparent)
      .enabled(!this.busy).accessibilityText(this.title+'，'+(this.expanded?'折叠':'展开')).onClick(this.onToggle)
  }
}
