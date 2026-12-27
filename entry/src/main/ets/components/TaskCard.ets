
import { StudyColors } from '../theme/StudyTheme';
import { DemoTask } from '../models/StudyModels';
import { homeworkUrgent, taskStatus } from '../services/HomeworkPresentation';

@Component
export struct TaskCard {
  @Prop task: DemoTask;
  @Prop now: number = Date.now();
  onToggle: (id: string) => void = (id: string) => {};
  onEdit: (task: DemoTask) => void = (task: DemoTask) => {};

  private syncedText(): string {
    return this.task.lastSyncedAt ? new Date(this.task.lastSyncedAt + 8*60*60*1000).toISOString().slice(0,16).replace('T',' ') : '';
  }

  build() {
    Row({ space: 12 }) {
      Button({ type: ButtonType.Normal }) {
        if (this.task.done) {
          Image($r('app.media.icon_check'))
            .width(17)
            .height(17)
        } else {
          Column()
            .width(19)
            .height(19)
            .backgroundColor(Color.Transparent)
            .border({ width: 1.5, color: '#ADB7A2' })
            .borderRadius(10)
        }
      }
      .width(40)
      .height(44)
      .backgroundColor(this.task.done ? StudyColors.lime : Color.Transparent)
      .borderRadius(14)
      .id('task-toggle-' + this.task.id)
      .enabled(!this.task.source && taskStatus(this.task)!=='completed')
      .accessibilityText((this.task.source ? '平台状态：' : taskStatus(this.task)!=='completed' ? '填写得分：' : '已完成：') + this.task.title)
      .onClick(() => this.onToggle(this.task.id))
      Column({ space: 7 }) {
        Text(this.task.title)
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.task.done ? StudyColors.muted : StudyColors.ink)
          .decoration({ type: this.task.done ? TextDecorationType.LineThrough : TextDecorationType.None })
        Text(this.task.course)
          .fontSize(10)
          .fontColor(StudyColors.muted)
        Text('截止时间 · ' + this.task.deadline)
          .fontSize(11)
          .fontColor(homeworkUrgent(this.task,this.now) ? '#B8493E' : StudyColors.muted)
        if (this.task.published) {
          Text('发布时间 · ' + this.task.published).fontSize(10).fontColor(StudyColors.muted)
        } else if (this.task.source) {
          Text('发布时间 · 未读取到').fontSize(10).fontColor(StudyColors.muted)
        }
        Text(this.task.status === 'awaiting_review' ? '待批阅' : this.task.done ? '已完成' : '未完成')
          .fontSize(11).fontColor(StudyColors.forest)
        if (this.task.done && this.task.score !== undefined) {
          Text(this.task.score.toString() + ' 分').fontSize(17).fontWeight(FontWeight.Bold).fontColor(StudyColors.forest)
        }
        if (this.task.lastSyncedAt) {
          Text('学习通 · 同步于 ' + this.syncedText())
            .fontSize(9).fontColor(StudyColors.muted)
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Button(this.task.source ? '删除' : '编辑', { type: ButtonType.Normal })
        .fontSize(11)
        .height(34)
        .fontColor(this.task.source ? '#B8493E' : StudyColors.forest)
        .backgroundColor(this.task.source ? '#F6E9E4' : '#EBEEE1')
        .id((this.task.source ? 'task-delete-' : 'task-edit-') + this.task.id)
        .accessibilityText((this.task.source ? '删除作业：' : '编辑作业：') + this.task.title)
        .onClick(() => this.onEdit(this.task))
    }
    .width('100%')
    .padding({ left: 10, right: 16, top: 17, bottom: 17 })
    .backgroundColor(StudyColors.surface)
    .border({ width: 1, color: StudyColors.line })
    .borderRadius(18)
    .margin({ bottom: 12 })
  }
}
