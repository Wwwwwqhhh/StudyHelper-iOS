export class RootBackService {
  private lastPress: number = -1;
  reset(): void { this.lastPress=-1; }
  press(now: number): string {
    if (this.lastPress >= 0 && now >= this.lastPress && now-this.lastPress < 2000) {
      this.reset(); return 'background';
    }
    this.lastPress=now; return 'prompt';
  }
}
