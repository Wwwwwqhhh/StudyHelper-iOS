
import { StudyColors } from '../theme/StudyTheme';
import { DemoTask } from '../models/StudyModels';
import { IconButton } from '../components/IconButton';
import { TaskCard } from '../components/TaskCard';
import { EmptyState } from '../components/EmptyState';
import { sortedHomework } from '../services/HomeworkPresentation';

@Component
export struct TasksScreen {

  @Prop tasks: DemoTask[] = [];
  @Prop taskFilter: number = 1;
  onSelectFilter: (filter: number) => void = () => {};
  onToggleTask: (id: string) => void = (id: string) => {};
  onAddTask: () => void = () => {};
  onClearTasks: () => void = () => {};
  onSendMessage: (text: string) => void = (text: string) => {};
  onEditTask: (task: DemoTask) => void = (task: DemoTask) => {};
  @State private search: string = '';
  @State private now: number = Date.now();
  private clockTimer: number = -1;

  aboutToAppear(): void { this.now=Date.now();this.clockTimer=setInterval(() => { this.now=Date.now(); },60000); }
  aboutToDisappear(): void { clearInterval(this.clockTimer); }

  private remainingTasks(): number {
    return this.tasks.filter((task: DemoTask) => task.status ? task.status === 'pending' : !task.done).length;
  }

  private visibleTasks(): DemoTask[] {
    return sortedHomework(this.tasks,this.now).filter((task: DemoTask) => {
      const status: string = task.status || (task.done ? 'completed' : 'pending');
      return (this.taskFilter === 0 || status === ['','pending','awaiting_review','completed'][this.taskFilter]) &&
        (task.title + ' ' + task.course).includes(this.search.trim());
    });
  }

  @Builder
  filterButton(label: string, filter: number) {
    Button(label, { type: ButtonType.Normal })
      .fontSize(12)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.taskFilter === filter ? '#FFFDF8' : StudyColors.muted)
      .backgroundColor(this.taskFilter === filter ? StudyColors.forest : Color.Transparent)
      .borderRadius(11)
      .height(37)
      .layoutWeight(1)
      .onClick(() => {
        this.onSelectFilter(filter);
      })
  }

  build() {
    Column() {
      Row() {
        Column({ space: 9 }) {
          Text(this.remainingTasks().toString() + ' 项待完成')
            .fontSize(18).fontWeight(FontWeight.Medium).fontColor(StudyColors.ink)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        IconButton({icon:$r('app.media.icon_trash_red'),label:'清空全部作业',isEnabled:this.tasks.length>0,
          onAction:() => this.onClearTasks()}).id('clear-all-tasks').margin({left:8,right:10})
        this.syncButton()
        IconButton({
          icon: $r('app.media.icon_plus'),
          label: '添加作业',
          onAction: () => this.onAddTask()
        })
        .id('add-task')
      }
      .width('100%')
      TextInput({placeholder:'搜索作业或课程',text:this.search}).height(42).backgroundColor('#EBEEE3')
        .borderRadius(14).margin({top:18}).onChange((value: string) => { this.search = value; })
      Row({ space: 6 }) {
        this.filterButton('全部', 0)
        this.filterButton('未完成', 1)
        this.filterButton('待批阅', 2)
        this.filterButton('已完成', 3)
      }
      .width('100%')
      .padding(5)
      .backgroundColor('#EBEEE3')
      .borderRadius(16)
      .margin({ top: 25, bottom: 20 })
      ForEach(this.visibleTasks(), (task: DemoTask) => {
        TaskCard({
          task: task, now: this.now,
          onToggle: (id: string) => this.onToggleTask(id),
          onEdit: (task: DemoTask) => this.onEditTask(task)
        })
      }, (task: DemoTask) => JSON.stringify(task))
      if (this.visibleTasks().length === 0) {
        EmptyState({
          title: '清单很轻，心也很轻。',
          description: '这个分类还没有作业，可以添加一项。'
        })
      }
      Text('作业保存在当前设备，重新启动后仍可查看。')
        .fontSize(10).fontColor(StudyColors.muted).margin({ top: 18, bottom: 24 })
    }
    .width('100%')
    .padding({ left: 24, right: 24 })
  }

  @Builder
  syncButton() {
      IconButton({icon:$r('app.media.icon_import_ai'),label:'同步本学期学习通作业',iconSize:28,
        onAction:() => this.onSendMessage('同步本学期学习通作业')}).id('sync-homework').margin({right:10})
  }
}
