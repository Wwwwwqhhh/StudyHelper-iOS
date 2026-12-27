import { StudyColors } from '../theme/StudyTheme';
import { IconButton } from '../components/IconButton';
import { HomeworkReminderRule, HomeworkReminderSettings, HomeworkReminderUnit, reminderHours,
  reminderRuleText, validReminderRule } from '../services/HomeworkReminderPlan';

@Component
export struct HomeworkReminderScreen {
  @Prop settings: HomeworkReminderSettings = { enabled: false, rules: [] };
  @Prop busy: boolean = false;
  @Prop notice: string = '';
  onClose: () => void = () => {};
  onToggle: () => void = () => {};
  onAdd: (rule: HomeworkReminderRule) => void = () => {};
  onRemove: (hours: number) => void = () => {};
  @State private adding: boolean = false;
  @State private amount: string = '';
  @State private unit: HomeworkReminderUnit = 'day';
  @State private error: string = '';

  private addRule(): void {
    const rule: HomeworkReminderRule = { amount: Number(this.amount), unit: this.unit };
    if (!/^\d+$/.test(this.amount) || !validReminderRule(rule)) {
      this.error = '请输入大于 0 的整数。';
      return;
    }
    if (this.settings.rules.some((item: HomeworkReminderRule): boolean => reminderHours(item) === reminderHours(rule))) {
      this.error = '这个提醒时间已经添加。';
      return;
    }
    this.onAdd(rule);
    this.adding = false;
  }

  @Builder
  unitOption(unit: HomeworkReminderUnit, label: string) {
    Button(label, { type: ButtonType.Normal }).layoutWeight(1).height(40).borderRadius(12)
      .backgroundColor(this.unit === unit ? StudyColors.forest : '#E9EDDF')
      .fontColor(this.unit === unit ? Color.White : StudyColors.forest)
      .accessibilitySelected(this.unit === unit)
      .onClick(() => { this.unit = unit; this.error = ''; })
  }

  build() {
    Column({ space: 18 }) {
      Row({ space: 12 }) {
        Button('返回').fontColor(StudyColors.forest).backgroundColor('#E9EDDF').onClick(this.onClose)
        Text('作业截止提醒').fontSize(24).fontWeight(FontWeight.Bold).fontColor(StudyColors.ink).layoutWeight(1)
      }.width('100%')
      Scroll() {
        Column({ space: 16 }) {
          Row({ space: 12 }) {
            Image($r('app.media.icon_bell')).width(24).height(24)
            Column({ space: 5 }) {
              Text('截止通知').fontSize(16).fontWeight(FontWeight.Medium).fontColor(StudyColors.ink)
              Text(this.settings.enabled ? '已开启' : '已关闭').fontSize(12).fontColor(StudyColors.muted)
            }.layoutWeight(1).alignItems(HorizontalAlign.Start)
            Button(this.settings.enabled ? '关闭' : '开启', { type: ButtonType.Normal })
              .id('homework-reminder-toggle').height(42).borderRadius(14).enabled(!this.busy)
              .accessibilityText(this.settings.enabled ? '关闭截止通知' : '开启截止通知')
              .backgroundColor(this.settings.enabled ? '#E9EDDF' : StudyColors.forest)
              .fontColor(this.settings.enabled ? StudyColors.forest : Color.White)
              .onClick(this.onToggle)
          }.width('100%').padding(16).backgroundColor(StudyColors.surface).borderRadius(18)
          if (this.notice) {
            Text(this.notice).width('100%').fontSize(12).lineHeight(19).fontColor(StudyColors.orange)
          }
          Row({ space: 12 }) {
            Text('提醒时间').fontSize(17).fontWeight(FontWeight.Bold).fontColor(StudyColors.ink).layoutWeight(1)
            IconButton({
              icon: $r('app.media.icon_plus'), label: '添加提醒时间', isEnabled: !this.busy && !this.adding,
              onAction: () => { this.amount = ''; this.unit = 'day'; this.error = ''; this.adding = true; }
            }).id('homework-reminder-add')
          }.width('100%')
          if (this.adding) {
            Column({ space: 10 }) {
              Text('每项作业截止前').fontSize(14).fontColor(StudyColors.ink)
              Row({ space: 8 }) {
                TextInput({ text: this.amount, placeholder: '输入数字' }).type(InputType.Number).maxLength(8)
                  .id('homework-reminder-amount').accessibilityText('提前数量').layoutWeight(2)
                  .height(40).backgroundColor(StudyColors.paper)
                  .onChange((value: string) => { this.amount = value; this.error = ''; })
                this.unitOption('day', '天')
                this.unitOption('hour', '小时')
              }.width('100%')
              if (this.error) Text(this.error).fontSize(12).fontColor(StudyColors.orange)
              Row({ space: 8 }) {
                Button('取消').height(36).fontColor(StudyColors.forest).backgroundColor('#E9EDDF')
                  .onClick(() => { this.adding = false; })
                Button('添加').id('homework-reminder-save').height(36).backgroundColor(StudyColors.forest)
                  .enabled(!this.busy).onClick(() => this.addRule())
              }.width('100%').justifyContent(FlexAlign.End)
            }.width('100%').alignItems(HorizontalAlign.Start).padding(14)
              .backgroundColor(StudyColors.surface).borderRadius(16)
          }
          ForEach(this.settings.rules, (rule: HomeworkReminderRule) => {
            Row({ space: 10 }) {
              Text('每项作业截止前 ' + reminderRuleText(rule)).fontSize(14).fontColor(StudyColors.ink).layoutWeight(1)
              IconButton({
                icon: $r('app.media.icon_trash_red'), iconSize: 18,
                label: '删除提前 ' + reminderRuleText(rule) + ' 的提醒', isEnabled: !this.busy,
                onAction: () => this.onRemove(reminderHours(rule))
              })
            }.width('100%').padding(12).backgroundColor(StudyColors.surface).borderRadius(14)
          }, (rule: HomeworkReminderRule): string => reminderHours(rule).toString())
          if (!this.adding && this.settings.rules.length === 0) {
            Text('还没有提醒时间').fontSize(13).fontColor(StudyColors.muted).width('100%').padding(12)
          }
          Text('仅提醒未完成且有截止时间的作业。已错过的提醒时间不会补发。')
            .width('100%').fontSize(12).lineHeight(19).fontColor(StudyColors.muted)
        }.width('100%').alignItems(HorizontalAlign.Start)
      }.width('100%').layoutWeight(1).align(Alignment.Top).scrollBar(BarState.Auto)
    }.padding(24).width('100%').height('100%').backgroundColor(StudyColors.paper)
  }
}
