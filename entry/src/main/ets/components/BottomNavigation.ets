import { StudyColors } from '../theme/StudyTheme';

export const MAIN_TAB_ORDER: number[] = [3, 1, 2, 4];
const NAV_PADDING: number = 24;
const NAV_GAP: number = 8;

@Component
export struct BottomNavigation {
  @Prop @Watch('clearDragSnap') selectedTab: number = 3;
  @Prop dragEnabled: boolean = true;
  @State private navWidth: number = 0;
  @State private dragging: boolean = false;
  @State private fingerX: number = 0;
  @State private snapIndex: number = -1;
  private snapTimer: number = -1;
  onSelect: (tab: number) => void = (tab: number) => {};
  onTabDragStart: () => boolean = () => false;
  onTabDragPosition: (position: number) => void = () => {};
  onTabDragEnd: (index: number) => void = () => {};

  aboutToDisappear(): void {
    clearTimeout(this.snapTimer);
    if (this.dragging) this.onTabDragEnd(-1);
  }

  private itemWidth(): number {
    return Math.max(0, (this.navWidth - NAV_PADDING * 2 - NAV_GAP * (MAIN_TAB_ORDER.length - 1)) /
      MAIN_TAB_ORDER.length);
  }

  private indicatorLeft(): number {
    const pitch: number = this.itemWidth() + NAV_GAP;
    return NAV_PADDING + (this.dragging ? this.fractionalIndex() : this.highlightIndex()) * pitch;
  }

  private fractionalIndex(): number {
    const pitch: number = this.itemWidth() + NAV_GAP;
    return Math.max(0, Math.min(MAIN_TAB_ORDER.length - 1,
      (this.fingerX - NAV_PADDING - this.itemWidth() / 2) / pitch));
  }

  private highlightIndex(): number {
    if (this.dragging) return Math.round(this.fractionalIndex());
    return this.snapIndex >= 0 ? this.snapIndex : Math.max(0, MAIN_TAB_ORDER.indexOf(this.selectedTab));
  }

  private clearDragSnap(): void {
    clearTimeout(this.snapTimer);
    this.snapIndex = -1;
  }

  private startDrag(event: GestureEvent): void {
    if (!this.dragEnabled || this.itemWidth() === 0 || event.fingerList[0] === undefined) return;
    if (!this.onTabDragStart()) return;
    this.clearDragSnap();
    this.dragging = true;
    this.updateDrag(event);
  }

  private updateDrag(event: GestureEvent): void {
    if (!this.dragging || event.fingerList[0] === undefined) return;
    if (!this.dragEnabled) {
      this.finishDrag();
      return;
    }
    this.fingerX = event.fingerList[0].localX;
    this.onTabDragPosition(this.fractionalIndex());
  }

  private finishDrag(): void {
    if (!this.dragging) return;

    this.snapIndex = Math.round(this.fractionalIndex());
    this.dragging = false;
    this.snapTimer = setTimeout(() => this.clearDragSnap(), 300);
    this.onTabDragEnd(this.snapIndex);
  }

  @Builder
  navItem(label: string, icon: Resource, tab: number) {
    Button({ type: ButtonType.Normal }) {
      Column({ space: 5 }) {
        Image(icon)
          .width(21)
          .height(21)
        Text(label)
          .fontSize(10)
          .fontWeight(MAIN_TAB_ORDER[this.highlightIndex()] === tab ? FontWeight.Bold : FontWeight.Normal)
          .fontColor(MAIN_TAB_ORDER[this.highlightIndex()] === tab ? StudyColors.forest : StudyColors.muted)
      }
      .width('100%')
    }
    .layoutWeight(1)
    .height(54)
    .backgroundColor(Color.Transparent)
    .borderRadius(16)
    .animation({ duration: 180, curve: Curve.EaseOut })
    .accessibilityText(label + (this.selectedTab === tab ? '，当前页面' : '，切换页面'))
    .onClick(() => { this.clearDragSnap(); this.onSelect(tab); })
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Row()
        .width(this.itemWidth()).height(54)
        .borderRadius(16).backgroundColor(this.dragging ? '#DCE8BE' : '#EBEFDC')
        .position({ x: this.indicatorLeft(), y: 10 })
        .animation({ duration: this.dragging ? 0 : 180, curve: Curve.EaseOut })
        .hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
      Row({ space: NAV_GAP }) {
        this.navItem('学伴', $r('app.media.icon_chat'), MAIN_TAB_ORDER[0])
        this.navItem('课表', $r('app.media.icon_schedule'), MAIN_TAB_ORDER[1])
        this.navItem('作业', $r('app.media.icon_tasks'), MAIN_TAB_ORDER[2])
        this.navItem('错题本', $r('app.media.icon_wrong_questions'), MAIN_TAB_ORDER[3])
      }
      .width('100%').height('100%')
      .padding({ left: NAV_PADDING, right: NAV_PADDING, top: 10, bottom: 14 })
    }
    .width('100%')
    .height(78)
    .backgroundColor(StudyColors.surface)
    .border({ width: { top: 1 }, color: StudyColors.line })
    .onAreaChange((_previous: Area, area: Area) => { this.navWidth = Number(area.width); })
    .gesture(
      GestureGroup(GestureMode.Sequence,
        LongPressGesture({ fingers: 1, duration: 130 }).onAction((event: GestureEvent) => this.startDrag(event)),
        PanGesture({ fingers: 1, direction: PanDirection.Horizontal, distance: 4 })
          .onActionStart((event: GestureEvent) => this.updateDrag(event))
          .onActionUpdate((event: GestureEvent) => this.updateDrag(event))
          .onActionEnd((event: GestureEvent) => {
            this.updateDrag(event);
            this.finishDrag();
          })
          .onActionCancel(() => this.finishDrag())
      ).onCancel(() => this.finishDrag())
    )
  }
}
