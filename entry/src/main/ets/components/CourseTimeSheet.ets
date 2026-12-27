
import { StudyColors } from '../theme/StudyTheme';
import { CourseTimetable, CoursePeriodTime } from '../models/CourseImportModels';
import { courseTimeMinutes, courseTimeText, validateCourseTimetable } from '../services/CourseTimetableService';

@Component
export struct CourseTimeSheet {
  @Prop timetable: CourseTimetable;
  @Prop busy: boolean = false;
  @Prop saveError: string = '';
  @State name: string = '';
  @State fixedDuration: boolean = true;
  @State durationText: string = '45';
  @State periods: CoursePeriodTime[] = [];
  @State error: string = '';
  onClose: () => void = () => {};
  onSave: (value: CourseTimetable) => void = (value: CourseTimetable) => {};

  aboutToAppear(): void {
    this.name = this.timetable.name;
    this.fixedDuration = this.timetable.fixedDuration;
    this.durationText = this.timetable.duration.toString();
    this.periods = JSON.parse(JSON.stringify(this.timetable.periods)) as CoursePeriodTime[];
  }

  private changedTime(index: number, start: boolean, value: string): void {
    this.error = '';
    this.periods = this.periods.map((period: CoursePeriodTime, position: number): CoursePeriodTime => {
      if (position !== index) return period;
      let end: string = start ? period.endTime : value;
      if (start && this.fixedDuration) {
        try { end = courseTimeText(courseTimeMinutes(value) + Number(this.durationText)); } catch { }
      }
      return { section: period.section, startTime: start ? value : period.startTime, endTime: end };
    });
  }

  private recalculateEnds(): void {
    this.error = '';
    if (!this.fixedDuration || !/^\d+$/.test(this.durationText)) return;
    this.periods = this.periods.map((period: CoursePeriodTime): CoursePeriodTime => {
      let end: string = period.endTime;
      try { end = courseTimeText(courseTimeMinutes(period.startTime) + Number(this.durationText)); } catch { }
      return { section: period.section, startTime: period.startTime, endTime: end };
    });
  }

  private addPeriod(): void {
    try {
      if (this.periods.length >= 30) throw new Error('最多设置 30 节课');
      const previous: CoursePeriodTime = this.periods[this.periods.length - 1];
      const start: number = courseTimeMinutes(previous.endTime) + 5;
      const end: string = courseTimeText(start + Number(this.durationText));
      this.periods = this.periods.concat([{ section: this.periods.length + 1, startTime: courseTimeText(start), endTime: end }]);
      this.error = '';
    } catch { this.error = '无法继续顺延：请调整时长或已有时间，使新增课程落在当天 00:00—23:59 内。'; }
  }

  private save(): void {
    try {
      const value: CourseTimetable = { name: this.name, fixedDuration: this.fixedDuration,
        duration: Number(this.durationText), periods: this.periods };
      validateCourseTimetable(value);
      this.error = '';
      this.onSave(value);
    } catch (error) { this.error = (error as Error).message; }
  }

  build() {
    Column({ space: 14 }) {
      Row({ space: 10 }) {
        Button('取消').id('course-time-cancel').fontSize(13)
          .fontColor(StudyColors.forest).backgroundColor('#E9EDDF')
          .enabled(!this.busy).onClick(this.onClose)
        Text('编辑上课时间').fontSize(23).fontWeight(FontWeight.Bold)
          .fontColor(StudyColors.ink).layoutWeight(1)
        Button(this.busy ? '保存中…' : '保存').id('course-time-save').fontSize(13)
          .fontColor('#FFFDF8').backgroundColor(StudyColors.forest)
          .enabled(!this.busy).onClick(() => this.save())
      }.width('100%')
      Text('24 小时制 · 修改后应用到课表，保存在当前设备。')
        .fontSize(12).lineHeight(21).fontColor(StudyColors.muted).width('100%')
      Scroll() {
        Column({ space: 14 }) {
          Column({ space: 10 }) {
            Text('时间表名称').fontSize(13).fontColor(StudyColors.ink)
            TextInput({ text: this.name, placeholder: '默认' }).id('course-time-name')
              .height(44).maxLength(30).backgroundColor('#E9EDDF').enabled(!this.busy)
              .onChange((value: string) => { this.name = value; this.error = ''; })
            Button(this.fixedDuration ? '已启用：固定上课时长' : '已关闭：固定上课时长')
              .id('course-time-fixed').fontSize(13).fontColor(StudyColors.forest).backgroundColor('#E9EDDF')
              .enabled(!this.busy).onClick(() => { this.fixedDuration = !this.fixedDuration; this.recalculateEnds(); })
            Text('固定时长时，修改上课时间会联动本节的下课时间。')
              .fontSize(11).fontColor(StudyColors.muted)
            Row({ space: 12 }) {
              Text('每节课时长（分钟）').fontSize(13).fontColor(StudyColors.ink).layoutWeight(1)
              TextInput({ text: this.durationText }).id('course-time-duration').type(InputType.Number)
                .width(90).height(42).maxLength(4).backgroundColor('#E9EDDF').enabled(!this.busy)
                .onChange((value: string) => { this.durationText = value; this.recalculateEnds(); })
            }.width('100%')
          }.width('100%').padding(16).alignItems(HorizontalAlign.Start)
          .backgroundColor(StudyColors.surface).borderRadius(16)
          Column({ space: 10 }) {
            ForEach(this.periods.map((period: CoursePeriodTime): number => period.section), (section: number) => {
              Row({ space: 8 }) {
                Text('第 ' + section.toString() + ' 节').fontSize(14)
                  .fontColor(StudyColors.ink).layoutWeight(1)
                TextInput({ text: this.periods[section - 1].startTime }).id('course-time-start-' + section.toString())
                  .accessibilityText('第' + section.toString() + '节上课时间')
                  .width(83).height(44).maxLength(5).fontSize(16).backgroundColor('#E9EDDF')
                  .enabled(!this.busy).onChange((value: string) => this.changedTime(section - 1, true, value))
                Text('—').fontColor(StudyColors.muted).fontSize(12)
                TextInput({ text: this.periods[section - 1].endTime }).id('course-time-end-' + section.toString())
                  .accessibilityText('第' + section.toString() + '节下课时间')
                  .width(83).height(44).maxLength(5).fontSize(16).backgroundColor('#E9EDDF')
                  .enabled(!this.busy && !this.fixedDuration).onChange((value: string) => this.changedTime(section - 1, false, value))
              }.width('100%').padding({ top: 7, bottom: 7 })
            }, (section: number) => section.toString())
          }.width('100%').padding(16).backgroundColor(StudyColors.surface).borderRadius(16)
          Row({ space: 10 }) {
            Button('添加一节').id('course-time-add').fontSize(13)
              .fontColor(StudyColors.forest).backgroundColor('#E9EDDF')
              .enabled(!this.busy && this.periods.length < 30).onClick(() => this.addPeriod())
            Button('移除末节').id('course-time-remove').fontSize(13)
              .fontColor(StudyColors.orange).backgroundColor('#F4EBE0')
              .enabled(!this.busy && this.periods.length > 1)
              .onClick(() => { this.periods = this.periods.slice(0, -1); this.error = ''; })
          }.width('100%')
        }.width('100%').padding({ bottom: 16 })
      }.width('100%').layoutWeight(1).align(Alignment.Top)
      if (this.error.length > 0 || this.saveError.length > 0) {
        Text(this.error || this.saveError).id('course-time-error').fontSize(12).lineHeight(20)
          .fontColor(StudyColors.orange).width('100%')
      }
    }.width('100%').height('100%').padding(20).backgroundColor(StudyColors.paper)
  }
}
