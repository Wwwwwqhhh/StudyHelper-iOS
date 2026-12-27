
import { StudyColors } from '../theme/StudyTheme';
import { aiConfigService } from '../services/AIConfigService';
import { AIConnectionResult, AIConnectionService } from '../services/AIConnectionService';
import { AI_TOOL_NAMES } from '../services/AIConfigParser';

@Component
export struct AIToolSettingsSheet {
  connection: AIConnectionService | undefined = undefined;
  onClose: () => void = () => {};
  onChanged: () => void = () => {};
  @State private toolsEnabled: boolean = false;
  @State private configured: boolean = false;
  @State private permissions: Record<string, boolean> = {};
  @State private busy: boolean = false;
  @State private error: string = '';

  aboutToAppear(): void { this.read(); }

  private read(): void {
    const profile = aiConfigService.getActiveProfile();
    this.configured = aiConfigService.getResult().status === 'configured';
    this.toolsEnabled = profile?.supportsToolCalling === true;
    const permissions: Record<string, boolean> = {};
    AI_TOOL_NAMES.forEach((name: string): void => { permissions[name] = profile?.toolPermissions?.[name] !== false; });
    this.permissions = permissions;
  }

  private async change(name: string, enabled: boolean): Promise<void> {
    if (this.busy || this.connection === undefined) return;
    this.busy = true;
    this.error = '';
    if (name.length === 0) this.toolsEnabled = enabled;
    else this.permissions[name] = enabled;
    try {
      const result: AIConnectionResult = name.length === 0 ? await this.connection.setCourseTools(enabled) :
        await this.connection.setToolPermission(name, enabled);
      this.read();

      if (result.status === 'success') this.onChanged();
      else this.error = result.message;
    } catch { this.read(); this.error = '工具权限保存失败，请重试'; }
    finally { this.busy = false; }
  }

  @Builder
  private permissionRow(name: string, title: string, description: string) {
    Row({ space: 14 }) {
      Column({ space: 6 }) {
        Text(title).fontSize(16).fontWeight(FontWeight.Medium).fontColor(StudyColors.ink)
        Text(description).fontSize(12).lineHeight(19).fontColor(StudyColors.muted)
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      Toggle({ type: ToggleType.Switch, isOn: this.permissions[name] === true }).id('ai-tool-' + name)
        .selectedColor(StudyColors.forest).accessibilityText(title)
        .enabled(this.configured && !this.busy).onChange((value: boolean) => this.change(name, value))
    }.width('100%').padding(16).borderRadius(16).backgroundColor(StudyColors.surface)
  }

  build() {
    Column({ space: 16 }) {
      Row({ space: 10 }) {
        Image($r('app.media.icon_toolbox')).width(40).height(40).padding(8)
          .borderRadius(13).backgroundColor(StudyColors.lime)
        Text('AI 工具权限').fontSize(24).fontWeight(FontWeight.Bold).fontColor(StudyColors.ink).layoutWeight(1)
        Button('关闭', { type: ButtonType.Normal }).id('ai-tools-close').height(42).fontSize(13)
          .fontColor(StudyColors.forest).backgroundColor(StudyColors.surface).borderRadius(13)
          .enabled(!this.busy).onClick(this.onClose)
      }.width('100%')
      Scroll() {
        Column({ space: 12 }) {
          Row({ space: 14 }) {
            Text('允许学伴调用工具').fontSize(16).fontWeight(FontWeight.Medium).fontColor(StudyColors.ink).layoutWeight(1)
            Toggle({ type: ToggleType.Switch, isOn: this.toolsEnabled }).id('ai-tools-enabled')
              .selectedColor(StudyColors.forest).accessibilityText('允许学伴调用工具')
              .enabled(this.configured && !this.busy).onChange((value: boolean) => this.change('', value))
          }.width('100%').padding(16).borderRadius(16).backgroundColor(StudyColors.surface)
          Text(this.configured ? '权限随当前模型连接保存，修改后立即生效。导入课表仍需逐次确认。' :
            '请先在 AI 连接设置中保存模型和密钥。').fontSize(12).lineHeight(20).fontColor(StudyColors.muted)
          this.permissionRow('query_schedule', '查询课表', '按你的提问读取本地课程、时间和教室。')
          this.permissionRow('query_homework', '查询作业', '按你的提问读取本地作业、状态和得分。')
          this.permissionRow('open_course_import', '导入课表', '发起网页课表识别，确认后保存到本机。')
          this.permissionRow('open_homework_sync', '同步学习通作业', '读取当前课表课程以匹配学习通，并更新本地作业。')
          this.permissionRow('web_search', '学习辅导网页搜索', '由辅导 Agent 决定何时查询，复用当前接口、模型和密钥；仅发送搜索词。')
          this.permissionRow('search_course_knowledge', '查询课程资料', '发送命中的资料片段。提问涉及图示且模型支持图片时，也会发送对应页的原图。')
          this.permissionRow('query_learning_notebook', '查询错题学习记录', '读取有限题目与历史作答，帮助分析薄弱点；历史错答不作为教材依据。')
          if (this.error.length > 0) Text(this.error).id('ai-tools-error').fontSize(13).fontColor('#864530')
        }.width('100%').alignItems(HorizontalAlign.Start).padding({ bottom: 20 })
      }.width('100%').layoutWeight(1).align(Alignment.Top).scrollBar(BarState.Auto)
    }.padding({ left: 20, right: 20, top: 18 }).width('100%').height('100%').backgroundColor(StudyColors.paper)
  }
}
