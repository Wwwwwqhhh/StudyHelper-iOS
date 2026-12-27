
import { StudyColors } from '../theme/StudyTheme';
import { ChaoxingIcon } from '../components/ChaoxingIcon';

@Component
export struct SettingsScreen {
  @Prop busy: boolean = false;
  @Prop chaoxingStatus: number = -1;
  onClose: () => void = () => {};
  onEditTimes: (event: ClickEvent) => void = () => {};
  onConfigureAI: (event: ClickEvent) => void = () => {};
  onConfigureTools: (event: ClickEvent) => void = () => {};
  onConfigureSpeech: (event: ClickEvent) => void = () => {};
  onKnowledgeLibrary: (event: ClickEvent) => void = () => {};
  onConnectChaoxing: (event: ClickEvent) => void = () => {};
  onHomeworkReminders: (event: ClickEvent) => void = () => {};

  @Builder
  settingRow(title: string, description: string, icon: Resource | undefined, id: string,
    action: (event: ClickEvent) => void) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 14 }) {
        Stack() {
          if (icon === undefined) {
            ChaoxingIcon()
          } else {
            Image(icon).width(22).height(22)
          }
        }.width(28).height(28)
        Column({ space: 6 }) {
          Text(title).fontSize(16).fontWeight(FontWeight.Medium)
            .fontColor(StudyColors.ink)
          Text(description).fontSize(11).lineHeight(18).fontColor(StudyColors.muted)
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        Image($r('app.media.icon_arrow')).width(18).height(18)
      }.width('100%').padding(20)
    }
    .id(id)
    .accessibilityText(title + '，' + description)
    .width('100%')
    .backgroundColor(StudyColors.surface)
    .borderRadius(18)

    .enabled(!this.busy)
    .opacity(this.busy ? 0.5 : 1)
    .onClick(action)
  }

  build() {
    Scroll() {
    Column({ space: 24 }) {
      Row() {
        Text('设置').fontSize(26).fontWeight(FontWeight.Bold).fontColor(StudyColors.ink).layoutWeight(1)
        Button('关闭').id('settings-close').fontColor(StudyColors.forest)
          .backgroundColor('#E9EDDF').onClick(this.onClose)
      }.width('100%')
      Column({ space: 12 }) {
        this.settingRow('AI 连接设置', '管理接口、模型与密钥', $r('app.media.icon_chat'),
          'settings-ai-connection', this.onConfigureAI)
        this.settingRow('AI 工具权限', '查询学伴可使用的工具', $r('app.media.icon_toolbox'),
          'settings-ai-tools', this.onConfigureTools)
        this.settingRow('语音识别设置', '下载本地模型与自定义云端转写接口', $r('app.media.icon_mic'),
          'settings-speech', this.onConfigureSpeech)
        this.settingRow('课程知识库', '管理学伴使用的课程资料', $r('app.media.icon_bookshelf'),
          'settings-knowledge-library', this.onKnowledgeLibrary)
        this.settingRow('学习通', this.chaoxingStatus === 1 ? '已连接 · 本机登录会话' : this.chaoxingStatus === 0 ? '请重新登录学习通' : '登录并管理本机学习通连接',
          undefined, 'settings-chaoxing', this.onConnectChaoxing)
        this.settingRow('作业截止提醒', '设置系统通知和提前提醒时间', $r('app.media.icon_bell'),
          'settings-homework-reminders', this.onHomeworkReminders)
        this.settingRow('编辑上课时间', '设置每一节课的开始与结束时间', $r('app.media.icon_schedule'),
          'settings-course-times', this.onEditTimes)
      }.width('100%')
    }
    .padding(24)
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .backgroundColor(StudyColors.paper)
    }.width('100%').height('100%').backgroundColor(StudyColors.paper)
  }
}
