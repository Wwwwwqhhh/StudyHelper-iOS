
import { StudyColors } from '../theme/StudyTheme';

@Component
export struct SpeechTranscriptPreview {
  @Prop text: string = '';
  @Prop interrupted: boolean = false;
  @State private followLatest: boolean = true;
  private scroller: Scroller = new Scroller();

  private showLatest(): void {
    this.followLatest = true;
    this.scroller.scrollEdge(Edge.Bottom);
  }

  build() {
    Column({ space: 6 }) {
      Row({ space: 8 }) {
        Text(this.interrupted ? '已识别内容 · 识别已中断' : '实时识别')
          .fontSize(12).fontWeight(FontWeight.Medium).fontColor(StudyColors.forest).layoutWeight(1)
        if (!this.followLatest) {
          Button('查看最新', { type: ButtonType.Normal }).id('chat-speech-follow-latest')
            .height(30).fontSize(12).fontColor(StudyColors.forest).backgroundColor(Color.Transparent)
            .onClick(() => this.showLatest())
        }
      }.width('100%')
      Scroll(this.scroller) {
        Text(this.text.length > 0 ? this.text : '正在等待你说话…').id('chat-speech-live-text')
          .width('100%').fontSize(15).lineHeight(23)
          .fontColor(this.text.length > 0 ? StudyColors.ink : StudyColors.muted)
          .copyOption(CopyOptions.InApp)
          .onAreaChange(() => { if (this.followLatest) this.scroller.scrollEdge(Edge.Bottom); })
      }.id('chat-speech-live-scroll').width('100%').height(92).align(Alignment.TopStart)
        .scrollBar(BarState.Auto)
        .onTouch((event: TouchEvent) => { if (event.type === TouchType.Down) this.followLatest = false; })
      if (!this.interrupted) {
        Text('文字会随识别修正，停止后加入草稿')
          .fontSize(11).fontColor(StudyColors.muted)
      }
    }.id('chat-speech-live-preview').width('100%').padding(10)
      .backgroundColor('#F1F3EB').border({ width: 1, color: StudyColors.line }).borderRadius(12)
  }
}
