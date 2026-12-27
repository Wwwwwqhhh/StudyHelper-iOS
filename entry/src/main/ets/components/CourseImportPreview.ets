
import { CourseImportDraft, CourseScheduleEntry } from '../models/CourseImportModels';
import { resolveMissingCourseWeeks } from '../services/CourseImportService';
import { courseDateDay, courseDateForWeek, courseDateLabel, courseToday, courseDatePickerValue, courseDateFromPicker, coursePickerDayCount } from '../services/CourseScheduleDate';
import { StudyColors } from '../theme/StudyTheme';

@Component
export struct CourseImportPreview {
  @Prop draft: CourseImportDraft;
  @Prop replacing: boolean = false;
  @Prop busy: boolean = false;
  @State startDate: string = '';
  @State confirmedReplace: boolean = false;
  @State showingEvidence: boolean = false;
  @Link pickerOpen: boolean;
  @State pickerYear: number = 2026;
  @State pickerMonth: number = 1;
  @State pickerDay: number = 1;
  @State choosingWeeks: boolean = false;
  @State weeksConfirmed: boolean = false;
  @State firstWeek: number = 1;
  @State lastWeek: number = 16;
  @State pickerFirstWeek: number = 1;
  @State pickerLastWeek: number = 16;
  onSave: (draft: CourseImportDraft, date: string) => void = (draft: CourseImportDraft, date: string) => {};
  onBack: () => void = () => {};
  onNotice: (text: string) => void = (text: string) => {};
  onWeeksConfirmed: (draft: CourseImportDraft) => void = (draft: CourseImportDraft) => {};

  aboutToAppear(): void {
    this.showImportNotices();
  }

  private importNotices(): string {
    const messages: string[] = this.draft.errors.concat(this.draft.warnings);


    if (this.draft.academicTerm.length === 0) messages.push('学期未识别，请核对网页所选学期。');


    if (this.draft.duplicateCount > 0) messages.push('已去除 ' + this.draft.duplicateCount.toString() + ' 条完全重复的安排。');
    return messages.join('\n\n');
  }

  private showImportNotices(): void {
    const message: string = this.importNotices();


    if (message.length > 0) this.onNotice(message);
  }

  private openDatePicker(): void {

    this.choosingWeeks = false;
    const date: Date = courseDatePickerValue(this.startDate || courseToday());
    this.pickerYear = date.getFullYear();
    this.pickerMonth = date.getMonth() + 1;
    this.pickerDay = date.getDate();
    this.pickerOpen = true;
  }

  private hasMissingWeeks(): boolean {
    return this.draft.entries.some((entry: CourseScheduleEntry): boolean => entry.weeks.length === 0);
  }

  private openWeekPicker(): void {
    this.pickerFirstWeek = this.firstWeek;
    this.pickerLastWeek = this.lastWeek;
    this.choosingWeeks = true;
    this.pickerOpen = true;
  }

  private confirmWeeks(): void {
    try {
      const resolved: CourseImportDraft = resolveMissingCourseWeeks(this.draft, this.pickerFirstWeek, this.pickerLastWeek);
      this.onWeeksConfirmed(resolved);
      this.firstWeek = this.pickerFirstWeek;
      this.lastWeek = this.pickerLastWeek;
      this.weeksConfirmed = true;

      this.confirmedReplace = false;
      this.pickerOpen = false;
      const overlaps: string[] = resolved.warnings.filter((text: string): boolean => text.includes('存在重叠安排'));


      if (overlaps.length > 0) this.onNotice(overlaps.join('\n'));
    } catch (error) { this.onNotice((error as Error).message); }
  }

  private weekLabel(entry: CourseScheduleEntry): string {


    if (entry.weeks.length > 0) return entry.weeksText;
    return this.weeksConfirmed ? this.firstWeek.toString() + '-' + this.lastWeek.toString() + '周（由你指定）' : '周次未提供，待你选择';
  }

  private saveConfirmedDraft(): void {



    if (!this.canSave()) return;
    try {
      const draft: CourseImportDraft = this.hasMissingWeeks() ?
        resolveMissingCourseWeeks(this.draft, this.firstWeek, this.lastWeek) : this.draft;
      this.onSave(draft, this.startDate);
    } catch (error) { this.onNotice((error as Error).message); }
  }

  private confirmDate(): void {
    try {
      const date: string = courseDateFromPicker(new Date(this.pickerYear, this.pickerMonth - 1, this.pickerDay));


      if (date !== this.startDate) this.confirmedReplace = false;
      this.startDate = date;
      this.pickerOpen = false;
    } catch { this.onNotice('请选择有效的开学日期。'); }
  }

  private wheelOptions(start: number, end: number, suffix: string): string[] {
    const options: string[] = [];
    for (let value: number = start; value <= end; value++) options.push(value.toString() + suffix);
    return options;
  }

  private clampPickerDay(): void {
    this.pickerDay = Math.min(this.pickerDay, coursePickerDayCount(this.pickerYear, this.pickerMonth));
  }

  private dateMessage(): string {


    if (this.startDate.length === 0) {
      return '每次导入需重新选择；第 1 周从这天开始，之后每周一切周。';
    }
    try {
      courseDateDay(this.startDate);
      return '首周：' + courseDateLabel(this.startDate) + ' 至 ' +
        courseDateLabel(courseDateForWeek(this.startDate, 1, 7)) + '\n第 2 周始于：' +
        courseDateLabel(courseDateForWeek(this.startDate, 2, 1));
    } catch {
      return '';
    }
  }

  private canSave(): boolean {
    try {
      courseDateDay(this.startDate);
      return !this.busy && !this.pickerOpen && this.draft.errors.length === 0 && this.draft.entries.length > 0 &&
        (!this.hasMissingWeeks() || this.weeksConfirmed) &&
        (!this.replacing || this.confirmedReplace);
    } catch {
      return false;
    }
  }

  build() {
    Stack() {
      Column({ space: 14 }) {
        Row() {
          Text('把课程，带回课间。')
            .fontSize(24)
            .fontWeight(FontWeight.Bold)
            .fontColor(StudyColors.ink)
            .layoutWeight(1)
          Button('返回网页')
            .fontColor(StudyColors.forest)
            .backgroundColor('#E9EDDF')
            .enabled(!this.busy)
            .onClick(this.onBack)
        }
        Text(this.draft.entries.length.toString() + ' 条上课安排 · ' + (this.draft.academicTerm || '本次课表'))
          .fontSize(12)
          .fontColor(StudyColors.muted)
          .width('100%')
        Button(this.startDate.length > 0 ? '开学日期：' + this.startDate.replace('-', '年').replace('-', '月') + '日 · ' +
          courseDateLabel(this.startDate).split(' · ')[1] : '点击选择开学日期（每次必选）')
          .id('course-start-date')
          .accessibilityText('本次开学日期')
          .width('100%')
          .height(48)
          .backgroundColor(StudyColors.surface)
          .fontColor(StudyColors.forest)
          .enabled(!this.busy)
          .onClick(() => this.openDatePicker())
        Text(this.dateMessage())
          .fontSize(12)
          .fontColor(StudyColors.forest)
          .width('100%')


        if (this.replacing) {
          Button(this.confirmedReplace ? '已确认替换当前课表' : '点击确认：替换当前课表')
            .id('course-confirm-replace')
            .fontSize(13)
            .fontColor(this.confirmedReplace ? StudyColors.forest : StudyColors.orange)
            .backgroundColor('#F4EBE0')
            .enabled(!this.busy)
            .onClick(() => { this.confirmedReplace = !this.confirmedReplace; })
          Text('只替换课表，不影响作业、会话和模型设置。')
            .fontSize(11)
            .fontColor(StudyColors.muted)
        }


        if (this.importNotices().length > 0) {
          Button('查看导入提示').id('course-preview-notices').fontSize(12).height(32)
            .fontColor(StudyColors.forest).backgroundColor('#E9EDDF').onClick(() => this.showImportNotices())
        }
        Scroll() {
          Column({ space: 10 }) {


            if (this.hasMissingWeeks()) {
              Text('网页未提供部分或全部课程的周次。请选择这些课程适用的起止周；已有周次不变。')
                .fontSize(12).lineHeight(20).fontColor(StudyColors.orange).width('100%')
              Button(this.weeksConfirmed ? '已确认适用周次：第 ' + this.firstWeek.toString() + '—' + this.lastWeek.toString() + ' 周 · 修改' :
                '选择无周次课程的适用起止周（必选）')
                .id('course-missing-weeks').width('100%').fontSize(13)
                .fontColor(StudyColors.forest).backgroundColor('#E9EDDF').enabled(!this.busy)
                .onClick(() => this.openWeekPicker())
            }


            if (this.draft.evidenceText !== undefined) {
              Button(this.showingEvidence ? '收起识别依据' : '查看识别依据与原文')
                .id('course-show-evidence')
                .fontSize(12)
                .fontColor(StudyColors.forest)
                .backgroundColor('#E9EDDF')
                .onClick(() => { this.showingEvidence = !this.showingEvidence; })


              if (this.showingEvidence) {
                Text(this.draft.evidenceText)
                  .fontSize(11)
                  .lineHeight(20)
                  .fontColor(StudyColors.muted)
                  .width('100%')
              }
            }
            ForEach(this.draft.entries, (entry: CourseScheduleEntry) => {
              Column({ space: 6 }) {
                Text(entry.title)
                  .fontSize(16)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(StudyColors.ink)
                Text('周' + ['一', '二', '三', '四', '五', '六', '日'][entry.weekday - 1] + ' · 第 ' +
                  entry.startSection.toString() + '—' + entry.endSection.toString() + ' 节 · ' + this.weekLabel(entry))
                  .fontSize(12)
                  .fontColor(StudyColors.forest)
                Text((entry.location || '教室未提供') + ' · ' + (entry.teacher || '教师未提供'))
                  .fontSize(11)
                  .fontColor(StudyColors.muted)
              }
              .alignItems(HorizontalAlign.Start)
              .width('100%')
              .padding(14)
              .backgroundColor(StudyColors.surface)
              .borderRadius(12)
            }, (entry: CourseScheduleEntry) => entry.id)
          }
            .width('100%')
        }
          .layoutWeight(1)
          .width('100%')
        Button(this.busy ? '正在保存…' : '确认保存')
          .id('course-save')
          .width('100%')
          .height(48)
          .backgroundColor(StudyColors.forest)
          .fontColor('#FFFDF8')
          .enabled(this.canSave())
          .onClick(() => this.saveConfirmedDraft())
      }
      .padding(20)
      .width('100%')
      .height('100%')
      .backgroundColor(StudyColors.paper)


      if (this.pickerOpen && !this.choosingWeeks) {
        Stack({ alignContent: Alignment.Center }) {
          Column().width('100%').height('100%').backgroundColor('#8820332B')
            .onClick(() => { this.pickerOpen = false; })
          Column({ space: 16 }) {
            Text('选择开学日期').fontSize(21).fontColor(StudyColors.ink)
            Row() {
              TextPicker({ range: this.wheelOptions(1900, 2200, '年'), selected: this.pickerYear - 1900 })
                .id('course-date-year').accessibilityText('年份：' + this.pickerYear.toString())
                .layoutWeight(1.3).height(240).defaultPickerItemHeight(44).canLoop(false)
                .onChange((_value: string | string[], index: number | number[]) => {


                  if (typeof index === 'number') { this.pickerYear = 1900 + index; this.clampPickerDay(); }
                })
              TextPicker({ range: this.wheelOptions(1, 12, '月'), selected: this.pickerMonth - 1 })
                .id('course-date-month').accessibilityText('月份：' + this.pickerMonth.toString())
                .layoutWeight(1).height(240).defaultPickerItemHeight(44).canLoop(false)
                .onChange((_value: string | string[], index: number | number[]) => {


                  if (typeof index === 'number') { this.pickerMonth = index + 1; this.clampPickerDay(); }
                })
              TextPicker({ range: this.wheelOptions(1, coursePickerDayCount(this.pickerYear, this.pickerMonth), '日'), selected: this.pickerDay - 1 })
                .id('course-date-day').accessibilityText('日期：' + this.pickerDay.toString())
                .layoutWeight(1).height(240).defaultPickerItemHeight(44).canLoop(false)
                .onChange((_value: string | string[], index: number | number[]) => {


                  if (typeof index === 'number') this.pickerDay = Math.min(index + 1, coursePickerDayCount(this.pickerYear, this.pickerMonth));
                })
            }.id('course-date-picker').width('100%')
            Row({ space: 12 }) {
              Button('取消').id('course-date-cancel').layoutWeight(1).height(44)
                .backgroundColor('#E9EDDF').fontColor(StudyColors.forest)
                .onClick(() => { this.pickerOpen = false; })
              Button('确定').id('course-date-confirm').layoutWeight(1).height(44)
                .backgroundColor(StudyColors.forest).fontColor('#FFFDF8')
                .onClick(() => this.confirmDate())
            }.width('100%')
          }.width('92%').padding(20).backgroundColor(StudyColors.paper).borderRadius(22)
        }.width('100%').height('100%')
      }


      if (this.pickerOpen && this.choosingWeeks) {
        Stack({ alignContent: Alignment.Center }) {
          Column().width('100%').height('100%').backgroundColor('#8820332B')
            .onClick(() => { this.pickerOpen = false; })
          Column({ space: 16 }) {
            Text('选择适用起止周').fontSize(21).fontColor(StudyColors.ink)
            Text('仅应用于网页没有周次的课程。请按学校实际安排选择，点击确定后才生效。')
              .fontSize(12).lineHeight(20).fontColor(StudyColors.muted)
            Row() {
              Column() {
                Text('开始周').fontSize(13).fontColor(StudyColors.forest)
                TextPicker({ range: this.wheelOptions(1, 60, '周'), selected: this.pickerFirstWeek - 1 })
                  .id('course-weeks-first').accessibilityText('开始周：' + this.pickerFirstWeek.toString())
                  .width('100%').height(200).defaultPickerItemHeight(44).canLoop(false)
                  .onChange((_value: string | string[], index: number | number[]) => {


                    if (typeof index === 'number') this.pickerFirstWeek = index + 1;
                  })
              }.layoutWeight(1)
              Column() {
                Text('结束周').fontSize(13).fontColor(StudyColors.forest)
                TextPicker({ range: this.wheelOptions(1, 60, '周'), selected: this.pickerLastWeek - 1 })
                  .id('course-weeks-last').accessibilityText('结束周：' + this.pickerLastWeek.toString())
                  .width('100%').height(200).defaultPickerItemHeight(44).canLoop(false)
                  .onChange((_value: string | string[], index: number | number[]) => {


                    if (typeof index === 'number') this.pickerLastWeek = index + 1;
                  })
              }.layoutWeight(1)
            }.width('100%')


            if (this.pickerFirstWeek > this.pickerLastWeek) {
              Text('开始周不能晚于结束周').fontSize(12).fontColor(StudyColors.orange)
            }
            Row({ space: 12 }) {
              Button('取消').id('course-weeks-cancel').layoutWeight(1).height(44)
                .backgroundColor('#E9EDDF').fontColor(StudyColors.forest)
                .onClick(() => { this.pickerOpen = false; })
              Button('确定').id('course-weeks-confirm').layoutWeight(1).height(44)
                .backgroundColor(StudyColors.forest).fontColor('#FFFDF8')
                .enabled(this.pickerFirstWeek <= this.pickerLastWeek)
                .onClick(() => this.confirmWeeks())
            }.width('100%')
          }.width('92%').padding(20).backgroundColor(StudyColors.paper).borderRadius(22)
        }.width('100%').height('100%')
      }
    }.width('100%').height('100%')
  }
}
