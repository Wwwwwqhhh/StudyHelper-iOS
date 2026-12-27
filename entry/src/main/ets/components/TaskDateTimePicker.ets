
import { StudyColors } from '../theme/StudyTheme';
import { coursePickerDayCount } from '../services/CourseScheduleDate';
import { homeworkDeadline } from '../services/HomeworkPresentation';

// Reuse the timetable's TextPicker wheels on both native platforms.
@Component
export struct TaskDateTimePicker {
  @Link value: string;
  label: string = '';
  initialStep: string = 'date';
  onClose: () => void = () => {};
  @State step: string = 'date';
  @State year: number = 2026;
  @State month: number = 1;
  @State day: number = 1;
  @State hour: number = 0;
  @State minute: number = 0;

  aboutToAppear(): void {
    const now: number = Date.now();
    const timestamp: number = homeworkDeadline({id:'picker',title:'',course:'',done:false,deadline:this.value},now);
    const date: Date = new Date((Number.isFinite(timestamp) ? timestamp : now)+28800000);
    this.year = Math.min(2200,Math.max(1900,date.getUTCFullYear()));
    this.month = date.getUTCMonth()+1;
    this.day = Math.min(date.getUTCDate(),coursePickerDayCount(this.year,this.month));
    this.hour = date.getUTCHours();
    this.minute = date.getUTCMinutes();
    this.step = this.initialStep;
  }

  private options(first: number, last: number, suffix: string): string[] {
    const items: string[] = [];
    for (let i: number=first; i<=last; i++) items.push(i.toString().padStart(2,'0')+suffix);
    return items;
  }

  private clampDay(): void { this.day = Math.min(this.day,coursePickerDayCount(this.year,this.month)); }

  private confirm(): void {

    if (this.step==='date') { this.step='time';return; }
    this.value=this.year.toString()+'-'+this.month.toString().padStart(2,'0')+'-'+this.day.toString().padStart(2,'0')+
      ' '+this.hour.toString().padStart(2,'0')+':'+this.minute.toString().padStart(2,'0');
    this.onClose();
  }

  build() {
    Stack({alignContent:Alignment.Center}) {
      Column().width('100%').height('100%').backgroundColor('#8820332B').onClick(this.onClose)
      Column({space:16}) {
        Text(this.label+' · '+(this.step==='date' ? '选择日期' : '选择时间'))
          .fontSize(20).fontWeight(FontWeight.Medium).fontColor(StudyColors.ink)
        Text(this.year.toString()+'年'+this.month.toString()+'月'+this.day.toString()+'日  '+
          this.hour.toString().padStart(2,'0')+':'+this.minute.toString().padStart(2,'0'))
          .fontSize(13).fontColor(StudyColors.muted)
        Row() {
          if (this.step==='date') {
            TextPicker({range:this.options(1900,2200,'年'),selected:this.year-1900})
              .layoutWeight(1.3).height(220).defaultPickerItemHeight(44).canLoop(false).accessibilityText('年份')
              .onChange((_value: string | string[],index: number | number[]) => {
                if (typeof index==='number') { this.year=1900+index;this.clampDay(); }
              })
            TextPicker({range:this.options(1,12,'月'),selected:this.month-1})
              .layoutWeight(1).height(220).defaultPickerItemHeight(44).canLoop(false).accessibilityText('月份')
              .onChange((_value: string | string[],index: number | number[]) => {
                if (typeof index==='number') { this.month=index+1;this.clampDay(); }
              })
            TextPicker({range:this.options(1,coursePickerDayCount(this.year,this.month),'日'),selected:this.day-1})
              .layoutWeight(1).height(220).defaultPickerItemHeight(44).canLoop(false).accessibilityText('日期')
              .onChange((_value: string | string[],index: number | number[]) => {
                if (typeof index==='number') this.day=Math.min(index+1,coursePickerDayCount(this.year,this.month));
              })
          } else {
            TextPicker({range:this.options(0,23,'时'),selected:this.hour})
              .layoutWeight(1).height(220).defaultPickerItemHeight(44).canLoop(false).accessibilityText('小时，24小时制')
              .onChange((_value: string | string[],index: number | number[]) => { if (typeof index==='number') this.hour=index; })
            TextPicker({range:this.options(0,59,'分'),selected:this.minute})
              .layoutWeight(1).height(220).defaultPickerItemHeight(44).canLoop(false).accessibilityText('分钟')
              .onChange((_value: string | string[],index: number | number[]) => { if (typeof index==='number') this.minute=index; })
          }
        }.width('100%')
        Row({space:12}) {
          Button('取消').layoutWeight(1).height(44).backgroundColor('#E9EDDF').fontColor(StudyColors.forest).onClick(this.onClose)
          if (this.step==='time') {
            Button('日期').height(44).backgroundColor('#E9EDDF').fontColor(StudyColors.forest).onClick(() => { this.step='date'; })
          }
          Button(this.step==='date' ? '下一步：时间' : '确定').layoutWeight(1).height(44)
            .backgroundColor(StudyColors.forest).fontColor('#FFFDF8').onClick(() => this.confirm())
        }.width('100%')
      }.width('92%').padding(20).backgroundColor(StudyColors.paper).borderRadius(22)
    }.width('100%').height('100%')
  }
}
