
import { MathMessagePane } from './MathMessagePane';
import { chatMathPlaceholderHeight } from '../services/ChatMathService';
import { StudyColors } from '../theme/StudyTheme';

const OFFSCREEN_GRACE_MS: number = 2000;
const MAX_OFFSCREEN_MATH_PANES: number = 3;
const retainedPanes: Map<number, () => void> = new Map();
let nextPaneId: number = 0;

@Component
export struct MathMessage {
  @Prop @Watch('resetPlaceholder') text: string = '';
  @State private mounted: boolean = false;
  @State private reservedHeight: number = 80;
  private paneId: number = ++nextPaneId;
  private releaseTimer: number = -1;

  aboutToAppear(): void { this.resetPlaceholder(); }
  aboutToDisappear(): void { this.cancelRelease(); }

  private resetPlaceholder(): void {
    this.reservedHeight = chatMathPlaceholderHeight(this.text);
  }

  private cancelRelease(): void {
    clearTimeout(this.releaseTimer);
    this.releaseTimer = -1;
    retainedPanes.delete(this.paneId);
  }

  private updateVisibility(visible: boolean): void {
    if (visible) {
      this.cancelRelease();
      this.mounted = true;
      return;
    }
    if (!this.mounted || this.releaseTimer !== -1) return;
    const release: () => void = () => {
      this.cancelRelease();
      this.mounted = false;
    };
    retainedPanes.set(this.paneId, release);

    this.releaseTimer = setTimeout(release, OFFSCREEN_GRACE_MS);
    if (retainedPanes.size > MAX_OFFSCREEN_MATH_PANES) {
      const oldest = retainedPanes.values().next();
      if (!oldest.done) oldest.value();
    }
  }

  build() {
    Column() {
      if (this.mounted) {
        MathMessagePane({ text: this.text, initialHeight: this.reservedHeight,
          onMeasured: (height: number) => {
            if (Number.isFinite(height) && height > 0 && Math.abs(this.reservedHeight - height) > 0.5) {
              this.reservedHeight = height;
            }
          } })
      } else {
        Blank().height(this.reservedHeight).width('100%')
      }
    }
    .width('100%')
    .backgroundColor(StudyColors.surface)
    .borderRadius({ topLeft: 5, topRight: 18, bottomLeft: 18, bottomRight: 18 })
    .onVisibleAreaChange([0, 0.01], (visible: boolean, ratio: number) => {
      this.updateVisibility(visible && ratio > 0);
    })
  }
}
