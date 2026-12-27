
import { StudyColors } from '../theme/StudyTheme';
import { DemoCourse } from '../models/StudyModels';
import { EmptyState } from '../components/EmptyState';
import { IconButton } from '../components/IconButton';
import { CoursePeriodTime, CourseScheduleEntry, CourseTimetable } from '../models/CourseImportModels';
import { courseToday, courseDateLabel, courseScheduleLastClassDate, courseScheduleProgress } from '../services/CourseScheduleDate';
import { createDefaultCourseTimetable } from '../services/CourseTimetableService';
import { buildCourseWeekGrid, CourseGridBlock, CourseGridDay, CourseWeekGrid } from '../services/CourseWeekGrid';

const PERIOD_HEIGHT: number = 79;
const TIME_WIDTH: number = 42;
const WEEKDAYS: string[] = ['一', '二', '三', '四', '五', '六', '日'];

interface CoursePalette {
  surface: string;
  accent: string;
  ink: string;
}

const COURSE_PALETTES: CoursePalette[] = [
  { surface: '#E1EDDB', accent: '#729B6A', ink: '#294B29' },
  { surface: '#DBECE9', accent: '#58A497', ink: '#21574E' },
  { surface: '#DDEAF4', accent: '#6B9FC0', ink: '#204C68' },
  { surface: '#F7ECCA', accent: '#C49A42', ink: '#604713' },
  { surface: '#F5E3D8', accent: '#CA8D70', ink: '#6F3B2B' },
  { surface: '#EEE3F1', accent: '#A387AF', ink: '#5A3A67' },
  { surface: '#F4E1E8', accent: '#C5819A', ink: '#70394E' }
];

@Component
export struct ScheduleScreen {
  @Prop @Watch('refreshSchedule') startDate: string = '';
  @Prop @Watch('refreshSchedule') entries: CourseScheduleEntry[] = [];
  @Prop @Watch('refreshGrid') today: string = courseToday();
  @Prop @Watch('refreshGrid') timetable: CourseTimetable = createDefaultCourseTimetable();
  @Prop canClear: boolean = false;
  @Link selectedDay: number;
  @Link @Watch('refreshGrid') selectedWeek: number;
  gridScroller: Scroller = new Scroller();
  onOpenCourse: (course: DemoCourse) => void = () => {};
  onImport: () => void = () => {};
  onClearSchedule: () => void = () => {};
  @State private grid: CourseWeekGrid = { days: [], periods: [] };
  @State private lastClassDate: string = '';
  @State private incomingGrid: CourseWeekGrid | undefined = undefined;
  private incomingScroller: Scroller = new Scroller();
  private incomingOffset: number = 0;
  private weekDirection: number = 1;

  aboutToAppear(): void {
    this.refreshSchedule();
  }

  private refreshGrid(): void {
    this.grid = buildCourseWeekGrid(this.entries, this.startDate, this.selectedWeek, this.today, this.timetable);
  }

  private refreshSchedule(): void {
    this.lastClassDate = courseScheduleLastClassDate(this.startDate, this.entries);
    this.refreshGrid();
  }

  private moveWeek(direction: number): void {
    if (this.incomingGrid !== undefined || (direction < 0 ? this.selectedWeek <= 1 : this.selectedWeek >= 60)) return;
    const previous: number = this.selectedWeek;
    const target: number = Math.max(1, Math.min(60, previous + direction));
    this.weekDirection = direction;
    this.incomingOffset = this.gridScroller.currentOffset()?.yOffset ?? 0;
    this.getUIContext().animateTo({ duration: 260, curve: Curve.EaseOut, onFinish: () => {
      if (this.selectedWeek === previous && this.startDate) this.selectedWeek = target;
      this.incomingGrid = undefined;
    } }, () => {
      this.incomingGrid = buildCourseWeekGrid(this.entries, this.startDate, target, this.today, this.timetable);
    });
  }

  private gridFor(incoming: boolean): CourseWeekGrid {
    return incoming ? this.incomingGrid ?? this.grid : this.grid;
  }

  private paletteFor(title: string): CoursePalette {

    let hash: number = 0;
    for (let index: number = 0; index < title.length; index++) hash = (Math.imul(31, hash) + title.charCodeAt(index)) | 0;
    return COURSE_PALETTES[(hash >>> 0) % COURSE_PALETTES.length];
  }

  private openBlock(block: CourseGridBlock): void {
    if (block.courses.length === 1) {
      this.onOpenCourse(block.courses[0]);
      return;
    }
    this.getUIContext().showActionSheet({
      title: '重叠课程',
      message: '选择一门课程查看详情',
      sheets: block.courses.map((course: DemoCourse): SheetInfo => ({
        title: course.title + ' · ' + course.sectionsText,
        action: () => this.onOpenCourse(course)
      }))
    });
  }

  @Builder
  weekBar() {
    Row({ space: 8 }) {
      Text(this.selectedWeek < 1 ? '尚未开学' : (this.selectedWeek > 60 ? '超出课表范围' : '第 ' + this.selectedWeek.toString() + ' 周'))
        .id('course-current-week')
        .fontSize(18).fontWeight(FontWeight.Medium).fontColor(StudyColors.ink)
        .layoutWeight(1)
      Button({ type: ButtonType.Normal }) {
        Image($r('app.media.icon_chevron_down')).width(18).height(18).rotate({ angle: 90 })
      }
        .id('course-prev-week').accessibilityText('上一周')
        .width(36).height(32).padding(0).borderRadius(10).backgroundColor('#E9EDDF')
        .opacity(this.selectedWeek > 1 ? 1 : 0.45)
        .enabled(this.selectedWeek > 1 && this.incomingGrid === undefined).onClick(() => this.moveWeek(-1))
      Button({ type: ButtonType.Normal }) {
        Image($r('app.media.icon_chevron_down')).width(18).height(18).rotate({ angle: -90 })
      }
        .id('course-next-week').accessibilityText('下一周')
        .width(36).height(32).padding(0).borderRadius(10).backgroundColor('#E9EDDF')
        .opacity(this.selectedWeek < 60 ? 1 : 0.45)
        .enabled(this.selectedWeek < 60 && this.incomingGrid === undefined).onClick(() => this.moveWeek(1))
    }.width('100%').padding({ left: 12, right: 12 })
  }

  @Builder
  dayHeader(incoming: boolean) {
    Row() {
      Text(this.gridFor(incoming).days.length ? Number(this.gridFor(incoming).days[0].date.slice(5, 7)).toString() + '月' : '')
        .width(TIME_WIDTH).fontSize(11).textAlign(TextAlign.Center).fontColor(StudyColors.muted)
      ForEach(this.gridFor(incoming).days, (day: CourseGridDay, index: number) => {
        Button({ type: ButtonType.Normal }) {
          Column({ space: 3 }) {
            Text('周' + WEEKDAYS[index]).fontSize(11).fontColor(StudyColors.ink)
            Text(day.date.slice(8)).fontSize(16).fontWeight(FontWeight.Medium)
              .fontColor(day.date === this.today ? StudyColors.forest : StudyColors.ink)
          }
        }
        .padding(0).height(47).layoutWeight(1).borderRadius(9)
        .id('course-day-' + index.toString())
        .accessibilityText(courseDateLabel(day.date) + (day.date === this.today ? '，今天' : '') + '，' + day.count.toString() + '门课程')
        .backgroundColor(index === this.selectedDay ? '#E9EDDF' : Color.Transparent)
        .onClick(() => { this.selectedDay = index; })
      }, (day: CourseGridDay): string => day.date)
    }.width('100%')
  }

  @Builder
  courseBlock(block: CourseGridBlock, palette: CoursePalette) {
    Button({ type: ButtonType.Normal }) {
      Column() {
        Row().width('100%').height(4).backgroundColor(palette.accent)
        Column({ space: 3 }) {
          Text(block.courses[0].title)
            .fontSize(11).fontWeight(FontWeight.Medium).fontColor(palette.ink)
            .maxLines(block.endSection === block.startSection ? 3 : 7)
            .textOverflow({ overflow: TextOverflow.Ellipsis }).wordBreak(WordBreak.BREAK_ALL)
            .width('100%')
          if (block.courses.length > 1) {
            Text('+' + (block.courses.length - 1).toString() + ' 门')
              .fontSize(9).fontColor(palette.ink).fontWeight(FontWeight.Medium)
          } else {
            if (block.endSection > block.startSection && block.courses[0].teacher) {
              Text(block.courses[0].teacher)
                .fontSize(10).fontColor(palette.ink).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            Text(block.courses[0].location)
              .fontSize(9).fontColor(palette.ink).maxLines(block.endSection === block.startSection ? 1 : 4)
              .textOverflow({ overflow: TextOverflow.Ellipsis }).wordBreak(WordBreak.BREAK_ALL)
          }
        }
        .width('100%').layoutWeight(1).padding({ left: 3, right: 3, top: 4, bottom: 3 })
        .justifyContent(FlexAlign.Center).alignItems(HorizontalAlign.Start)
      }.width('100%').height('100%')
    }
    .padding(0).borderRadius(8).clip(true)
    .backgroundColor(palette.surface)
    .width('93%').height((block.endSection - block.startSection + 1) * PERIOD_HEIGHT - 4)
    .position({ x: '3.5%', y: (block.startSection - 1) * PERIOD_HEIGHT + 2 })
    .accessibilityText(block.courses[0].title + '，' + block.courses[0].sectionsText +
      (block.courses.length > 1 ? '，另有 ' + (block.courses.length - 1).toString() + ' 门重叠课程' : '，' + block.courses[0].location))
    .onClick(() => this.openBlock(block))
  }

  @Builder
  periodGrid(incoming: boolean) {
    Row() {
      Column() {
        ForEach(this.gridFor(incoming).periods, (period: CoursePeriodTime) => {
          Column({ space: 3 }) {
            if (period.startTime) {
              Text(period.startTime).fontSize(9).fontColor(StudyColors.muted)
            }
            Text(period.section.toString()).fontSize(15).fontWeight(FontWeight.Medium).fontColor(StudyColors.ink)
              .accessibilityText('第' + period.section.toString() + '节')
            if (period.endTime) {
              Text(period.endTime).fontSize(9).fontColor(StudyColors.muted)
            }
          }
          .width('100%').height(PERIOD_HEIGHT).justifyContent(FlexAlign.Center)
          .border({ width: { bottom: 1 }, color: StudyColors.line })
        }, (period: CoursePeriodTime): string => period.section.toString() + period.startTime + period.endTime)
      }.width(TIME_WIDTH)
      ForEach(this.gridFor(incoming).days, (day: CourseGridDay, dayIndex: number) => {
        Stack({ alignContent: Alignment.TopStart }) {
          Column() {
            ForEach(this.gridFor(incoming).periods, (period: CoursePeriodTime) => {
              Row().width('100%').height(PERIOD_HEIGHT)
                .border({ width: { bottom: 1 }, color: StudyColors.line })
            }, (period: CoursePeriodTime): string => period.section.toString())
          }.width('100%')
          ForEach(day.blocks, (block: CourseGridBlock) => {
            this.courseBlock(block, this.paletteFor(block.courses[0].title))
          }, (block: CourseGridBlock): string => JSON.stringify(block))
        }
        .layoutWeight(1)
        .height(this.gridFor(incoming).periods.length * PERIOD_HEIGHT)
        .backgroundColor(dayIndex === this.selectedDay ? '#F0F1E7' : StudyColors.surface)
        .border({ width: { left: 1 }, color: StudyColors.line })
      }, (day: CourseGridDay): string => JSON.stringify(day))
    }.width('100%').alignItems(VerticalAlign.Top)
  }

  private termProgressPercent(): number {
    return courseScheduleProgress(this.startDate, this.lastClassDate, this.today);
  }

  @Builder
  weekPanel(incoming: boolean) {
    Column() {
      this.dayHeader(incoming)
      if (this.gridFor(incoming).days[this.selectedDay] !== undefined) {
        Text(courseDateLabel(this.gridFor(incoming).days[this.selectedDay].date) + ' · ' +
          (this.gridFor(incoming).days[this.selectedDay].date < this.startDate ? '尚未开学' :
            this.gridFor(incoming).days[this.selectedDay].count.toString() + ' 条安排'))
          .id(incoming ? '' : 'course-selected-date').width('100%').textAlign(TextAlign.Center)
          .fontSize(11).fontColor(StudyColors.muted).padding({ top: 4, bottom: 6 })
      }
      Scroll(incoming ? this.incomingScroller : this.gridScroller) {
        this.periodGrid(incoming)
      }.width('100%').layoutWeight(1).align(Alignment.Top).scrollBar(BarState.Auto)
        .initialOffset({ yOffset: incoming ? this.incomingOffset : 0 })
    }.width('100%').height('100%').padding({ left: 5, right: 5 }).backgroundColor(StudyColors.paper)
      .hitTestBehavior(this.incomingGrid !== undefined ? HitTestMode.None : HitTestMode.Default)
      .accessibilityLevel(incoming ? 'no-hide-descendants' : 'auto')
  }

  @Builder
  termProgress() {
    Stack({ alignContent: Alignment.Center }) {
      Stack({ alignContent: Alignment.Start }) {
        Row().width(this.termProgressPercent().toString() + '%')
          .height(5).backgroundColor('#88A76A').borderRadius(3)
        Image($r('app.media.term_progress_stripes')).width('100%').height(5).objectFit(ImageFit.Fill)
      }
      .width('100%').height(7).padding(1).borderRadius(4)
      .border({ width: 1, color: StudyColors.forest }).backgroundColor('#E4E8D8').clip(true)
      Row()
        .width(7).height(7)
        .backgroundColor(StudyColors.surface)
        .border({ width: 1, color: StudyColors.forest })
        .borderRadius(1.5).rotate({ angle: 45 })
      Image($r('app.media.term_progress_plane'))
        .width(18).height(18)
        .position({ x: this.termProgressPercent().toString() + '%', y: '50%' })
        .markAnchor({ x: 9, y: 9 })
    }
    .width('100%').height(17)
    .accessibilityText('学期进度百分之' + Math.round(this.termProgressPercent()).toString())
  }

  build() {
    Column({ space: 11 }) {
      Row({space:10}) {
        Column({ space: 1 }) {
          Row({ space: 4 }) {
            Text(this.startDate ? this.startDate.replace(/-/g, '.') : '尚未导入课表')
              .id('schedule-term-dates')
              .maxLines(1).fontFamily('serif').fontSize(12).fontWeight(FontWeight.Medium)
              .fontColor(StudyColors.ink).letterSpacing(0.3)
            if (this.startDate) {
              Text(this.lastClassDate.replace(/-/g, '.') || '暂无课程')
                .maxLines(1).fontFamily('serif').fontSize(12).fontWeight(FontWeight.Medium)
                .fontColor(StudyColors.ink).letterSpacing(0.3)
            }
          }.width('100%').justifyContent(FlexAlign.SpaceBetween)
          if (this.lastClassDate) {
            this.termProgress()
          }
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        IconButton({
          icon: $r('app.media.icon_trash_red'),
          label: '清除当前课表',
          isEnabled: this.canClear,
          onAction: () => this.onClearSchedule()
        })
        .id('schedule-clear-course')
        IconButton({icon:$r('app.media.icon_import'),label:'从教务网站导入课表',onAction:() => this.onImport(),iconSize:28})
          .id('schedule-import-course')
      }.width('100%').padding({ left: 20, right: 20 })
      if (this.startDate.length > 0) {
        this.weekBar()
        Stack({ alignContent: Alignment.TopStart }) {
          this.weekPanel(false)
          if (this.incomingGrid !== undefined) {
            Column() {
              this.weekPanel(true)
            }.width('100%').height('100%')
              .transition(TransitionEffect.asymmetric(
                TransitionEffect.move(this.weekDirection > 0 ? TransitionEdge.END : TransitionEdge.START),
                TransitionEffect.IDENTITY))
          }
        }.width('100%').layoutWeight(1).clip(true).id('course-week-grid')
      } else {
        Text(courseDateLabel(this.today)).fontSize(14).fontColor(StudyColors.forest).margin({ left: 20 })
        Column() {
          EmptyState({ title: '你的课程，还没到这里。', description: '登录学校网页，进入个人课表后点击“读取课表”。' })
        }.width('100%').padding({ left: 20, right: 20 })
      }
    }
    .width('100%').height('100%').clip(true)
    .alignItems(HorizontalAlign.Start)
  }
}
