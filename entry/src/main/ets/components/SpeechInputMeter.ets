import { SPEECH_INPUT_LEVEL_COLUMNS, SPEECH_INPUT_LEVEL_HISTORY } from '../services/SpeechInputLevel';

const DOT_PITCH: number = 4.5;
const DOT_SIZE: number = 2.8;
const EDGE_INSET: number = 7;
const END_INSET: number = 8;
const ACTIVE_COLOR: string = 'rgba(59, 132, 105, 0.15)';
const QUIET_COLOR: string = 'rgba(59, 132, 105, 0.07)';

// Keep high-frequency updates outside the observed chat message tree.
export class SpeechMeterHistory {
  levels: number[] = [];
  redraw: () => void = () => {};

  push(level: number): void {
    if (level < 0) this.levels.length = 0;
    else {
      this.levels.push(level);
      if (this.levels.length > SPEECH_INPUT_LEVEL_HISTORY) this.levels.shift();
    }
    this.redraw();
  }
}

@Component
export struct SpeechInputMeter {
  history: SpeechMeterHistory = new SpeechMeterHistory();
  private timer: number = -1;

  aboutToAppear(): void {
    this.history.redraw = () => {
      if (this.timer !== -1) return;
      this.timer = setTimeout(() => {
        this.timer = -1;
        this.draw();
      }, 0);
    };
  }

  aboutToDisappear(): void {
    clearTimeout(this.timer);
    this.timer = -1;
    this.history.redraw = () => {};
  }
  private pen: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true));
  private canvasWidth: number = 0;
  private canvasHeight: number = 0;

  private draw(): void {
    const ctx: CanvasRenderingContext2D = this.pen;
    ctx.clearRect(0, 0, this.canvasWidth, this.canvasHeight);
    const levels: number[] = this.history.levels;
    if (levels.length === 0 || this.canvasWidth < 80 || this.canvasHeight <= END_INSET * 2) return;

    const rows: number = Math.floor((this.canvasHeight - 2 * END_INSET) / DOT_PITCH);
    const historyStart: number = levels.length - rows;
    const offsetY: number = (this.canvasHeight - (rows - 1) * DOT_PITCH - DOT_SIZE) / 2;
    for (let pass: number = 0; pass < 2; pass++) {
      ctx.beginPath();
      ctx.fillStyle = pass === 0 ? QUIET_COLOR : ACTIVE_COLOR;
      for (let row: number = 0; row < rows; row++) {
        const level: number = levels[historyStart + row] ?? 0;
        if ((level === 0) !== (pass === 0)) continue;
        const dots: number = Math.min(SPEECH_INPUT_LEVEL_COLUMNS, Math.max(1, level));
        const y: number = offsetY + row * DOT_PITCH;
        for (let column: number = 0; column < dots; column++) {
          const x: number = EDGE_INSET + column * DOT_PITCH;
          ctx.rect(x, y, DOT_SIZE, DOT_SIZE);
          ctx.rect(this.canvasWidth - x - DOT_SIZE, y, DOT_SIZE, DOT_SIZE);
        }
      }
      ctx.fill();
    }
  }

  build() {
    Canvas(this.pen)
      .id('chat-speech-input-meter')
      .width('100%').height('100%')
      .hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
      .onReady(() => this.draw())
      .onAreaChange((_previous: Area, area: Area) => {
        this.canvasWidth = Number(area.width);
        this.canvasHeight = Number(area.height);
        this.draw();
      })
  }
}
