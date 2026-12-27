

import { StudyColors } from '../theme/StudyTheme';
import { currentPlatform } from '../services/CurrentPlatform';
import { DemoCourse } from '../models/StudyModels';
import { StudyBadge } from './StudyBadge';
import { TaskDateTimePicker } from './TaskDateTimePicker';

@Component
export struct BottomSheet {
  @Link sheet: string;
  @Link draftTitle: string;
  @Link draftCourse: string;
  @Link draftDeadline: string;
  @Link draftPublished: string;
  @Link draftStatus: string;
  @Link draftScore: string;
  @Prop originalTaskStatus: string = 'pending';
  @Prop hasScore: boolean = false;
  @Prop activeCourse: DemoCourse;
  @Prop cloudMode: boolean = false;
  @Prop editingTask: boolean = false;
  @Prop busy: boolean = false;
  @State timeField: string = '';
  @State timeStep: string = 'date';
  days: string[] = ['一', '二', '三', '四', '五'];
  draftController: TextInputController = new TextInputController();
  onResetDemo: () => void = () => {};
  onAddTask: () => void = () => {};
  onShowNotice: (text: string) => void = (text: string) => {};
  onDeleteTask: () => void = () => {};
  onCompleteTask: () => void = () => {};

  @Builder
  primaryButton(label: string, action: () => void) {
    Button(label, { type: ButtonType.Normal })
      .width('100%')
      .height(48)
      .fontSize(14)
      .fontWeight(FontWeight.Medium)
      .fontColor('#FFFDF8')
      .backgroundColor(StudyColors.forest)
      .borderRadius(14)
      .margin({ top: 20 })
      .onClick(action)
      .enabled(!this.busy)
  }

  @Builder
  timeRow(label: string, value: string, field: string) {
    Row({space:8}) {
      Text(label).fontSize(12).fontColor(StudyColors.muted).width(58)
      Button(value.includes(' ') ? value.split(' ')[0] : value && value!=='未设置截止时间' ? value : '选择日期')
        .layoutWeight(1).height(42).fontSize(12).backgroundColor('#EBEEE1').fontColor(StudyColors.forest)
        .enabled(!this.busy).onClick(() => { this.draftController.stopEditing();this.timeStep='date';this.timeField=field; })
      Button(/\d{1,2}:\d{2}/.test(value) ? (value.match(/\d{1,2}:\d{2}/) || [''])[0] : '时间')
        .width(72).height(42).fontSize(12).backgroundColor('#EBEEE1').fontColor(StudyColors.forest)
        .enabled(!this.busy).onClick(() => { this.draftController.stopEditing();this.timeStep='time';this.timeField=field; })
    }.width('100%')
  }

  build() {
    Stack() {
    Column() {
      Blank()
        .width('100%')
        .onClick(() => {
          this.sheet = '';
        })
      Column({ space: 12 }) {
        Row() {
          Text(this.sheet === 'about' ? '关于这次课间' :
            this.sheet === 'task' ? (this.editingTask ? '整理这件小事' : '记下一件小事') :
            '课程小卡片')
            .fontSize(23)
            .fontWeight(FontWeight.Bold)
            .fontColor(StudyColors.ink)
            .layoutWeight(1)
          Button('关闭', { type: ButtonType.Normal })
            .fontSize(12)
            .height(34)
            .fontColor(StudyColors.muted)
            .backgroundColor('#EBEEE1')
            .borderRadius(10)
            .onClick(() => {
              this.sheet = '';
            })
        }
        .width('100%')
        if (this.sheet === 'about') {
          Text('校园学习助手 · UI PROTOTYPE 01')
            .fontSize(10)
            .letterSpacing(1)
            .fontColor(StudyColors.orange)
          Text('暖白纸面、松绿书签、一点秋日的黄。\n先把学习生活整理得舒服，再接入真实能力。')
            .fontSize(14)
            .lineHeight(24)
            .fontColor(StudyColors.ink)
          Text((this.cloudMode ? '支持云端文本问答、本机会话历史、作业保存和本地/云端语音输入。学习通在设置中登录后，可向学伴提出同步作业的请求。' :
            '连接模型后可使用云端问答。会话、作业和课表保存在本机。麦克风支持本地/云端语音输入，识别后需确认发送。') +
            '暂无语音合成。' + (currentPlatform() === 'ios' ? 'iOS 版仍在测试中。' : ''))
            .fontSize(12)
            .lineHeight(21)
            .fontColor(StudyColors.muted)
          Text('恢复示例仅重置原来的三项示例作业，不删除个人作业、历史会话或模型连接。')
            .fontSize(11)
            .fontColor(StudyColors.muted)
          this.primaryButton('恢复示例作业', () => this.onResetDemo())
        } else if (this.sheet === 'task') {
          Text('先记下来，就已经开始了。')
            .fontSize(13)
            .fontColor(StudyColors.muted)
          TextInput({
            placeholder: '例如：复习数据库第三章',
            text: this.draftTitle,
            controller: this.draftController
          })
            .height(52)
            .fontSize(15)
            .fontColor(StudyColors.ink)
            .backgroundColor('#EBEEE1')
            .borderRadius(14)
            .maxLength(60)
            .onChange((value: string) => {
              this.draftTitle = value;
            })
          TextInput({ placeholder: '课程（选填）', text: this.draftCourse })
            .height(44)
            .fontSize(13)
            .backgroundColor('#EBEEE1')
            .maxLength(60)
            .onChange((value: string) => {
              this.draftCourse = value;
            })
          this.timeRow('发布时间',this.draftPublished,'published')
          this.timeRow('截止时间',this.draftDeadline,'deadline')
            Text(this.originalTaskStatus==='pending' ? '未完成' : this.hasScore ? '已完成 · 已评分' : '待批阅 · 尚未评分')
              .fontSize(12).fontColor(StudyColors.forest)
            if (this.editingTask && this.originalTaskStatus==='pending') {
              Button('标记完成').fontColor(StudyColors.forest).backgroundColor('#EBEEE1')
                .enabled(!this.busy).onClick(this.onCompleteTask)
            }
            if (this.originalTaskStatus!=='pending') {
              TextInput({placeholder:this.hasScore ? '得分（不可留空）' : '补填得分（选填）',text:this.draftScore}).height(44).backgroundColor('#EBEEE1')
                .onChange((value: string) => { this.draftScore = value; })
            }
          Text('未评分项留在待批阅，填写得分后转为已完成；已有得分不可清空。')
            .fontSize(11)
            .fontColor(StudyColors.muted)
          this.primaryButton(this.editingTask ? '保存修改' : '加入学习清单', () => this.onAddTask())
          if (this.editingTask) {
            Button('删除这项作业', { type: ButtonType.Normal })
              .width('100%')
              .height(38)
              .fontSize(12)
              .fontColor(StudyColors.orange)
              .backgroundColor('#F4EBE0')
              .enabled(!this.busy)
              .onClick(this.onDeleteTask)
          }
        } else if (this.sheet === 'course') {
          StudyBadge({ label: this.activeCourse.category, fillColor: this.activeCourse.color })
          Text(this.activeCourse.title)
            .fontSize(26)
            .fontWeight(FontWeight.Bold)
            .fontColor(StudyColors.ink)
          Text('周' + this.days[this.activeCourse.day] + '  ' + this.activeCourse.start +
            '—' + this.activeCourse.end + '\n' + (this.activeCourse.sectionsText ? this.activeCourse.sectionsText + ' · ' : '') + this.activeCourse.location)
            .fontSize(14)
            .lineHeight(25)
            .fontColor(StudyColors.muted)
          Text((this.activeCourse.teacher || '教师未提供') + '\n' + (this.activeCourse.weeksText || ''))
            .fontSize(12)
            .fontColor(StudyColors.muted)
          this.primaryButton('为这门课记一项作业', () => {
            this.draftTitle = this.activeCourse.title + '学习任务';
            this.draftCourse = this.activeCourse.title;
            this.draftDeadline = '';
            this.sheet = 'task';
          })
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 26, right: 26, top: 26, bottom: 30 })
      .backgroundColor(StudyColors.surface)
      .borderRadius({ topLeft: 28, topRight: 28 })
      .transition(this.sheet === 'course' ? TransitionEffect.asymmetric(
        TransitionEffect.move(TransitionEdge.BOTTOM).animation({ duration: 260, curve: Curve.EaseOut }),
        TransitionEffect.IDENTITY) : TransitionEffect.IDENTITY)
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#6620332B')
    if (this.timeField==='published') {
      TaskDateTimePicker({value:this.$draftPublished,label:'发布时间',initialStep:this.timeStep,onClose:() => { this.timeField=''; }})
    } else if (this.timeField==='deadline') {
      TaskDateTimePicker({value:this.$draftDeadline,label:'截止时间',initialStep:this.timeStep,onClose:() => { this.timeField=''; }})
    }
    }.width('100%').height('100%')
  }
}
