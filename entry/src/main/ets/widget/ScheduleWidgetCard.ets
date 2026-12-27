import { StudyColors } from '../theme/StudyTheme';
import { ScheduleWidgetBlock, ScheduleWidgetView } from '../services/ScheduleWidgetData';

const widgetStorage: LocalStorage = new LocalStorage();
const DAYS: string[] = ['一', '二', '三', '四', '五', '六', '日'];

@Entry(widgetStorage)
@Component
struct ScheduleWidgetCard {
  @LocalStorageProp('grid') @Watch('readGrid') gridJson: string = '';
  @LocalStorageProp('nextGrid') @Watch('readGrid') nextGridJson: string = '';
  @State private refreshAngle: number = 0;
  @State private nextWeek: boolean = false;
  @State private grid: ScheduleWidgetView = {
    today: '', week: 0, term: '', days: [], todayColumn: -1, rows: 0, starts: [], ends: [],
    blocks: [], message: '打开课间学伴，导入你的课表'
  };

  aboutToAppear(): void {
    this.readGrid();
  }

  private readGrid(): void {
    const json: string = this.nextWeek ? this.nextGridJson : this.gridJson;
    if (json) this.grid = JSON.parse(json) as ScheduleWidgetView;
  }

  private openSchedule(): void {
    postCardAction(this, { action: 'router', abilityName: 'EntryAbility', params: { scheduleWidget: 'course' } });
  }

  private refreshSchedule(): void {
    postCardAction(this, { action: 'message', params: { message: 'refreshSchedule' } });
  }

  @Builder
  periodAxis() {
    Column() {
      ForEach(this.grid.starts, (time: string, index: number) => {
        Column() {
          Text((index + 1).toString() + (time ? '\n' + time : '') +
            (this.grid.ends?.[index] ? '\n' + this.grid.ends[index] : ''))
            .minFontSize(5).maxFontSize(9).maxLines(3)
            .textAlign(TextAlign.Center).fontColor(StudyColors.ink).width('100%').height('100%')
        }.width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
      }, (time: string, index: number): string => index.toString() + time)
    }.width(28).height('100%')
  }

  @Builder
  blockCell(block: ScheduleWidgetBlock) {
    Column() {
      Text(block.details ?? (block.title + (block.room ? '\n' + block.room : '')))
        .minFontSize(6).maxFontSize(12).maxLines((block.last - block.first + 1) * 5)
        .fontWeight(FontWeight.Medium).fontColor(block.ink).width('100%').height('100%')
    }
    .width('94%').height((block.last - block.first + 1) * 100 / this.grid.rows + '%')
    .position({ x: '3%', y: ((block.first - 1) * 100 / this.grid.rows).toString() + '%' })
    .padding({ left: 2, right: 2, top: 2, bottom: 1 }).justifyContent(FlexAlign.Center)
    .backgroundColor(block.fill).borderRadius(5).clip(true)
  }

  @Builder
  dayColumn(index: number) {
    Stack({ alignContent: Alignment.TopStart }) {
      Column() {
        ForEach(this.grid.starts, (_time: string, row: number) => {
          Row().width('100%').layoutWeight(1).border({ width: { bottom: 0.5 }, color: StudyColors.line })
        }, (_time: string, row: number): string => row.toString())
      }.width('100%').height('100%')
      ForEach(this.grid.blocks.filter((block: ScheduleWidgetBlock): boolean => block.day === index),
        (block: ScheduleWidgetBlock) => {
          this.blockCell(block)
        }, (block: ScheduleWidgetBlock): string => JSON.stringify(block))
    }
    .layoutWeight(1).height('100%').borderRadius(5)
    .backgroundColor(index === this.grid.todayColumn ? '#EAF0DF' : Color.Transparent)
  }

  build() {
    Column({ space: 5 }) {
      Row({ space: 6 }) {
        Text(this.nextWeek ? '下周课表' : '本周课表')
          .fontSize(16).fontWeight(FontWeight.Bold).fontColor(StudyColors.forest).layoutWeight(1)
          .onClick(() => this.openSchedule())
        Text(this.grid.week > 0 ? '第 ' + this.grid.week.toString() + ' 周' : '').fontSize(10).fontColor(StudyColors.muted)
        Text('↻').width(30).height(32).textAlign(TextAlign.Center)
          .fontSize(20).fontColor(StudyColors.forest)
          .rotate({ angle: this.refreshAngle, z: 1 })
          .accessibilityText('刷新课表')
          .onClick(() => {
            animateTo({ duration: 750, curve: Curve.Linear }, () => {
              this.refreshAngle += 360;
            });
            this.refreshSchedule();
          })
        Text(this.nextWeek ? '返回本周' : '查看下周')
          .fontSize(11).fontColor(StudyColors.forest)
          .padding({ left: 8, right: 8, top: 6, bottom: 6 }).borderRadius(8).backgroundColor('#EAF0DF')
          .onClick(() => {
            this.nextWeek = !this.nextWeek;
            this.readGrid();
            this.refreshSchedule();
          })
      }.width('100%')
      if (this.grid.message) {
        Column() {
          Text(this.grid.message).fontSize(12).fontColor(StudyColors.muted)
        }.width('100%').layoutWeight(1).justifyContent(FlexAlign.Center).onClick(() => this.openSchedule())
      } else {
        Row() {
          Blank().width(28)
          ForEach(this.grid.days, (day: string, index: number) => {
            Column({ space: 1 }) {
              Text(DAYS[index]).fontSize(10).fontWeight(FontWeight.Medium)
                .fontColor(index === this.grid.todayColumn ? StudyColors.forest : StudyColors.ink)
              Text(day).fontSize(8).fontColor(StudyColors.muted)
            }.layoutWeight(1)
          }, (day: string): string => day)
        }.width('100%')
        ForEach([this.nextWeek], (_next: boolean) => {
          List() {
            ListItem() {
              Row() {
                this.periodAxis()
                ForEach(DAYS, (day: string, index: number) => {
                  this.dayColumn(index)
                }, (day: string): string => day)
              }.width('100%').height(this.grid.rows * 44).onClick(() => this.openSchedule())
            }
          }.width('100%').layoutWeight(1)
        }, (next: boolean): string => next ? 'next' : 'current')
      }
    }
    .width('100%').height('100%').padding(10)
    .backgroundColor(StudyColors.paper).borderRadius(20).clip(true)
  }
}
