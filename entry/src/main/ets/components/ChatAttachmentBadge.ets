
import { chatAttachmentType } from '../services/ChatAttachment';
import { StudyColors } from '../theme/StudyTheme';

@Component
export struct ChatAttachmentBadge {
  @Prop @Watch('drawIcon') fileName: string = '';
  private icon: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true));

  private drawIcon(): void {
    const ctx = this.icon;
    ctx.clearRect(0, 0, 32, 32);
    ctx.strokeStyle = StudyColors.forest;
    ctx.lineWidth = 1.6;
    ctx.lineJoin = 'round';
    ctx.lineCap = 'round';
    ctx.beginPath();
    if (chatAttachmentType(this.fileName) === '图片') {
      ctx.rect(7, 8, 18, 16);
      ctx.moveTo(7, 20);
      ctx.lineTo(13, 14);
      ctx.lineTo(18, 19);
      ctx.lineTo(21, 16);
      ctx.lineTo(25, 20);
      ctx.moveTo(21, 12);
      ctx.arc(20, 12, 1, 0, Math.PI * 2);
    } else {
      ctx.moveTo(10, 7);
      ctx.lineTo(17, 7);
      ctx.lineTo(22, 12);
      ctx.lineTo(22, 25);
      ctx.lineTo(10, 25);
      ctx.closePath();
      ctx.moveTo(17, 7);
      ctx.lineTo(17, 12);
      ctx.lineTo(22, 12);
      ctx.moveTo(13, 17);
      ctx.lineTo(19, 17);
      ctx.moveTo(13, 21);
      ctx.lineTo(19, 21);
    }
    ctx.stroke();
  }

  build() {
    Row({ space: 8 }) {
      Canvas(this.icon).width(32).height(32).borderRadius(8).backgroundColor('#DDE8D9')
        .onReady(() => this.drawIcon())
      Column({ space: 2 }) {
        Text(this.fileName).id('chat-attachment-name').fontSize(13).fontColor(StudyColors.ink)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(chatAttachmentType(this.fileName) === '图片' ?
          '图片 · ' + this.fileName.slice(this.fileName.lastIndexOf('.') + 1).toUpperCase() :
          chatAttachmentType(this.fileName)).fontSize(11).fontColor(StudyColors.muted)
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
    }.padding({ left: 6, right: 6, top: 4, bottom: 4 })
  }
}
