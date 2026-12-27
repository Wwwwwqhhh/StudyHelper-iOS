
import { StudyColors } from '../theme/StudyTheme';

@Component
export struct AIKeySheet {
  @Link draft: string;
  @Link urlDraft: string;
  @Link modelFilter: string;
  @Prop saving: boolean = false;
  @Prop fetching: boolean = false;
  @Prop testing: boolean = false;
  @Prop testMessage: string = '';
  @Prop testSucceeded: boolean = false;
  @Prop models: string[] = [];
  @Prop activeModel: string = '';
  @Prop errorText: string = '';
  onDiscover: () => void = () => {};
  onTest: () => void = () => {};
  onSelect: (model: string) => void = (model: string) => {};
  onDraftChange: () => void = () => {};
  onClear: () => void = () => {};
  onClose: () => void = () => {};

  private filteredModelOptions(): SelectOption[] {
    const query: string = this.modelFilter.trim().toLowerCase();
    return this.models.filter((model: string): boolean => model.toLowerCase().indexOf(query) >= 0)
      .map((model: string): SelectOption => { return { value: model }; });
  }

  build() {
    Column() {
      Column({ space: 16 }) {
        Row({ space: 10 }) {
          Image($r('app.media.icon_chat')).width(40).height(40).padding(9)
            .borderRadius(13).backgroundColor(StudyColors.lime)
          Text('AI 连接设置').fontSize(24).fontWeight(FontWeight.Bold).fontColor(StudyColors.ink).layoutWeight(1)
          Button('关闭', { type: ButtonType.Normal }).id('ai-connection-close').height(42).fontSize(13)
            .fontColor(StudyColors.forest).backgroundColor(StudyColors.surface).borderRadius(13)
            .enabled(!this.saving).onClick(this.onClose)
        }.width('100%')
        Scroll() {
          Column({ space: 14 }) {
            Text(this.activeModel.length > 0 ? '当前模型：' + this.activeModel : '尚未选择云端模型')
              .fontSize(13).fontColor(StudyColors.forest)
            Text('API URL').fontSize(14).fontColor(StudyColors.ink)
            TextInput({ text: this.urlDraft, placeholder: 'https://example.com/v1' })
              .id('ai-api-url')
              .type(InputType.URL)
              .maxLength(2048).height(52).fontSize(14).backgroundColor('#EBEEE1').borderRadius(14)
              .enabled(!this.saving).onChange((value: string) => { this.urlDraft = value; this.onDraftChange(); })
            Text('API Key').fontSize(14).fontColor(StudyColors.ink)
            TextInput({ text: this.draft, placeholder: '粘贴 API Key' })
              .id('ai-api-key')
              .type(InputType.Password).showPasswordIcon(false).maxLength(2048)
              .height(52).fontSize(14).backgroundColor('#EBEEE1').borderRadius(14)
              .enabled(!this.saving).onChange((value: string) => { this.draft = value; this.onDraftChange(); })
            Text('填写 OpenAI 兼容接口地址，获取模型后点击一项即可保存。密钥仅保存在本应用的私有存储中。')
              .fontSize(12).lineHeight(21).fontColor(StudyColors.muted)
            Row({ space: 10 }) {
              Button(this.fetching ? '正在获取模型…' : '获取模型列表')
                .layoutWeight(1).height(48).backgroundColor(StudyColors.forest)
                .fontColor('#FFFDF8').enabled(!this.saving && !this.fetching && !this.testing).onClick(this.onDiscover)
              Button(this.testing ? '测试中…' : '测试连接')
                .id('ai-test-connection').layoutWeight(1).height(48).backgroundColor(StudyColors.forest)
                .fontColor('#FFFDF8').enabled(!this.saving && !this.fetching && !this.testing).onClick(this.onTest)
            }.width('100%')
            if (this.testMessage.length > 0) {
              Text(this.testMessage).fontSize(12).lineHeight(21)
                .fontColor(this.testSucceeded ? StudyColors.forest : StudyColors.orange)
            }
            if (this.errorText.length > 0) {
              Text(this.errorText).fontSize(12).fontColor(StudyColors.orange)
            }
            if (this.models.length > 0) {
              Text(this.saving ? '正在保存模型配置…' : '请选择支持文本对话的模型（' + this.models.length.toString() + ' 个）')
                .fontSize(13).fontColor(StudyColors.ink)
              Text('列表包含接口返回的模型，具体对话权限与能力以服务商为准。')
                .fontSize(12).fontColor(StudyColors.muted)
              TextInput({ text: this.modelFilter, placeholder: '搜索模型名称' })
                .id('ai-model-filter')
                .height(44).backgroundColor('#EBEEE1').borderRadius(12).enabled(!this.saving)
                .onChange((value: string) => { this.modelFilter = value; })
              if (this.filteredModelOptions().length > 0) {
                Select(this.filteredModelOptions())
                  .selected(-1).value('点击选择模型')
                  .width('100%').height(48).font({ size: 13 })
                  .fontColor(StudyColors.forest).backgroundColor('#EBEEE1').borderRadius(12)

                  .optionHeight(240).optionWidth(OptionWidthMode.FIT_TRIGGER)
                  .optionFont({ size: 13 }).optionFontColor(StudyColors.forest)
                  .menuBackgroundColor(StudyColors.surface)
                  .enabled(!this.saving && !this.fetching && !this.testing)
                  .onSelect((_index: number, model: string) => this.onSelect(model))
              } else {
                Text('没有匹配的模型，请尝试其他关键词')
                  .fontSize(12).fontColor(StudyColors.muted)
              }
            }
            Button('清空连接配置')
              .width('100%').height(48).backgroundColor('#EBEEE1')
              .fontColor(StudyColors.orange).enabled(!this.saving).onClick(this.onClear)
            Text('清除已保存的地址、密钥和模型，重启后仍保持未配置。')
              .fontSize(12).lineHeight(21).fontColor(StudyColors.muted)
          }.width('100%').alignItems(HorizontalAlign.Start).padding({ bottom: 16 })
        }.layoutWeight(1).width('100%').align(Alignment.Top).scrollBar(BarState.Auto)
      }.width('100%').height('100%').alignItems(HorizontalAlign.Start)
      .padding({ left: 20, right: 20, top: 18, bottom: 20 }).backgroundColor(StudyColors.paper)
    }.width('100%').height('100%').backgroundColor(StudyColors.paper)
  }
}
