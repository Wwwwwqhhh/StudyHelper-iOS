
import { StudyColors } from '../theme/StudyTheme';

const ICON_SIZE: number = 28;

@Component
export struct ChaoxingIcon {
  private context: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true));

  private drawMark(): void {
    const ctx: CanvasRenderingContext2D = this.context;
    ctx.clearRect(0, 0, ICON_SIZE, ICON_SIZE);
    ctx.save();
    ctx.scale(ICON_SIZE / 100, ICON_SIZE / 100);
    ctx.fillStyle = StudyColors.surface;
    ctx.beginPath();

    // The four trails sweep into the star. Coordinates use a 100-unit drawing grid.
    ctx.moveTo(0, 93);
    ctx.bezierCurveTo(9, 62, 34, 37, 73, 22);
    ctx.lineTo(77, 28);
    ctx.bezierCurveTo(41, 43, 10, 68, 16, 94);
    ctx.closePath();

    ctx.moveTo(25, 94);
    ctx.bezierCurveTo(16, 66, 47, 42, 75, 28);
    ctx.lineTo(80, 32);
    ctx.bezierCurveTo(52, 47, 28, 71, 42, 94);
    ctx.closePath();

    ctx.moveTo(50, 94);
    ctx.bezierCurveTo(28, 71, 55, 44, 78, 31);
    ctx.lineTo(84, 36);
    ctx.bezierCurveTo(60, 52, 40, 72, 70, 94);
    ctx.closePath();

    ctx.moveTo(80, 94);
    ctx.bezierCurveTo(51, 81, 49, 60, 78, 36);
    ctx.lineTo(85, 35);
    ctx.bezierCurveTo(61, 61, 59, 77, 97, 93);
    ctx.lineTo(94, 94);
    ctx.closePath();
    ctx.fill();

    ctx.beginPath();
    ctx.moveTo(73, 6);
    ctx.lineTo(84, 18);
    ctx.lineTo(99, 13);
    ctx.lineTo(91, 26);
    ctx.lineTo(99, 38);
    ctx.lineTo(84, 35);
    ctx.lineTo(74, 49);
    ctx.lineTo(73, 34);
    ctx.lineTo(60, 29);
    ctx.lineTo(73, 22);
    ctx.closePath();
    ctx.fill();
    ctx.restore();
  }

  build() {
    Canvas(this.context)
      .width(ICON_SIZE).height(ICON_SIZE)
      .backgroundColor(StudyColors.forest).borderRadius(6).clip(true)
      .onReady(() => this.drawMark())
  }
}
