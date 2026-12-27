
import { StudyColors } from '../theme/StudyTheme';
import { DemoMessage } from '../models/StudyModels';
import { MarkdownMessage } from './MarkdownMessage';
import { hasRichChatText } from '../services/ChatMathService';
import { chatAttachmentName, chatAttachmentQuestion } from '../services/ChatAttachment';
import { ChatAttachmentBadge } from './ChatAttachmentBadge';
import { tutoringReplyBody, tutoringWebSources, WebSearchSource } from '../services/ExistingConnectionWebSearch';
import { KnowledgeCitation, knowledgeReplyBody, knowledgeCitations, resolveKnowledgeCitation } from '../services/KnowledgeCitations';

@Component
export struct MessageBubble {
  @Prop message: DemoMessage;
  @Prop busy: boolean = false;
  @Prop longReplyThreshold: number = 0;
  @Prop replyViewportHeight: number = 0;
  @State private replyHeight: number = 0;
  private replyScroller: Scroller = new Scroller();
  onImportAction: (id: string, open: boolean) => void = (id: string, open: boolean) => {};
  onKnowledgeCitation: (citation: KnowledgeCitation) => void = () => {};

  private replyBody(): string { return knowledgeReplyBody(tutoringReplyBody(this.message.text)); }
  private openKnowledge(url: string): void {
    const citation: KnowledgeCitation | undefined = resolveKnowledgeCitation(tutoringReplyBody(this.message.text), url);
    if (citation !== undefined) this.onKnowledgeCitation(citation);
  }

  private isLongReply(): boolean {
    return this.longReplyThreshold > 0 && this.replyHeight >= this.longReplyThreshold &&
      this.replyHeight > this.replyViewportHeight;
  }

  @Builder
  private assistantReply() {
    Stack({ alignContent: Alignment.End }) {
      Scroll(this.replyScroller) {
        Column() {
          if (hasRichChatText(this.replyBody())) {
            MarkdownMessage({ text: this.replyBody(), onLink: (url: string) => this.openKnowledge(url) })
          } else {
            Text(this.replyBody())
              .fontSize(14).lineHeight(23).fontColor(StudyColors.ink)
              .padding(16).backgroundColor(StudyColors.surface)
              .borderRadius({ topLeft: 5, topRight: 18, bottomLeft: 18, bottomRight: 18 })
              .constraintSize({ maxWidth: '92%' })
          }
          if (knowledgeCitations(tutoringReplyBody(this.message.text)).length > 0) {
            Column({ space: 8 }) {
              Text('课程资料依据').fontSize(12).fontColor(StudyColors.muted)
              ForEach(knowledgeCitations(tutoringReplyBody(this.message.text)), (citation: KnowledgeCitation) => {
                Text(citation.citationId.substring(1) + ' · ' + citation.courseName + ' / ' + citation.title +
                  (citation.page !== undefined ? ' / 第' + citation.page.toString() + '页' : citation.heading ? ' / ' + citation.heading : ''))
                  .fontSize(12).fontColor(StudyColors.forest).width('100%')
                  .onClick(() => this.onKnowledgeCitation(citation))
              }, (citation: KnowledgeCitation): string => citation.citationId)
            }.alignItems(HorizontalAlign.Start).padding(12).width('92%')
          }
          if (tutoringWebSources(this.message.text).length > 0) {
            Column({ space: 8 }) {
              Text('联网资料来源').fontSize(12).fontColor(StudyColors.muted)
              ForEach(tutoringWebSources(this.message.text), (source: WebSearchSource) => {
                Hyperlink(source.url, source.title || source.url).color(StudyColors.forest)
                  .width('100%').accessibilityText(source.title + ' ' + source.url)
              }, (source: WebSearchSource): string => source.url)
            }.alignItems(HorizontalAlign.Start).padding(12).width('92%')
          }
        }.width('100%').alignItems(HorizontalAlign.Start)
          .onAreaChange((_previous: Area, area: Area) => { this.replyHeight = Number(area.height); })
      }
      .width('100%')
      .height(this.isLongReply() ? this.replyViewportHeight : 'auto')
      .align(Alignment.TopStart)
      .scrollBar(BarState.Off)
      .enableScrollInteraction(this.isLongReply())
      .nestedScroll({ scrollForward: NestedScrollMode.SELF_FIRST, scrollBackward: NestedScrollMode.SELF_FIRST })
      .edgeEffect(EdgeEffect.None)
      if (this.isLongReply()) {
        ScrollBar({ scroller: this.replyScroller, direction: ScrollBarDirection.Vertical, state: BarState.On }) {
          Column().width(4).height(Math.max(18, this.replyViewportHeight ** 2 / this.replyHeight))
            .borderRadius(2).backgroundColor('#82958A')
        }
        .id('long-reply-scrollbar')
        .width(12)
        .height(this.replyViewportHeight)
        .offset({ x: 16 })
      }
    }.width('100%').padding({ right: 40 })
  }

  build() {
    Column({ space: 8 }) {
      if (this.message.role !== 'user') {
        Text(this.message.role === 'error' ? '连接提示' : '课间学伴')
          .fontSize(12).fontWeight(FontWeight.Medium).fontColor('#56675E')
      }
      if (this.message.role === 'assistant') {
        this.assistantReply()
      } else if (this.message.role === 'user' && chatAttachmentName(this.message.text).length > 0) {
        Column({ space: 5 }) {
          ChatAttachmentBadge({ fileName: chatAttachmentName(this.message.text) })
          Text(chatAttachmentQuestion(this.message.text)).fontSize(15).lineHeight(25).fontColor(StudyColors.ink)
        }.alignItems(HorizontalAlign.Start).padding(12).backgroundColor('#E8EDE2').borderRadius(16)
          .constraintSize({ maxWidth: '85%' })
      } else {
        Text(this.message.text)
          .fontSize(15).lineHeight(25).fontColor(StudyColors.ink)
          .padding(12)
          .backgroundColor(this.message.role === 'user' ? '#E8EDE2' : '#FAEBE1')
          .borderRadius(16)
          .constraintSize({ maxWidth: this.message.role === 'user' ? '85%' : '100%' })
      }
      if (this.message.importActionId !== undefined) {
        Column({ space: 10 }) {
          Text('教务课表导入')
            .fontSize(17)
            .fontWeight(FontWeight.Medium)
            .fontColor(StudyColors.forest)
          Text(this.message.importActionState === 'pending' ?
            '确认后打开教务网页。请自行登录并进入课表；读取、云端识别和保存分别由你确认。' :
            this.message.importActionState === 'browsing' ? '等待你在网页中读取并确认课表' :
            this.message.importActionState === 'saved' ? '已完成本次导入；当前课表请到课表页查看。' :
            this.message.importActionState === 'cancelled' ? '本次导入已取消' : '本次操作已结束，请重新发起导入')
            .fontSize(12)
            .lineHeight(21)
            .fontColor(StudyColors.muted)
          if (this.message.importActionState === 'pending') {
            Row({ space: 8 }) {
              Button('暂不导入')
                .id('course-agent-cancel')
                .height(40)
                .fontSize(12)
                .backgroundColor('#E8EBDF')
                .fontColor(StudyColors.forest)
                .enabled(!this.busy)
                .onClick(() => this.onImportAction(this.message.importActionId || '', false))
              Button('去导入课表')
                .id('course-agent-open')
                .height(40)
                .fontSize(12)
                .backgroundColor(StudyColors.forest)
                .fontColor('#FFFDF8')
                .enabled(!this.busy)
                .onClick(() => this.onImportAction(this.message.importActionId || '', true))
            }
          }
        }
        .alignItems(HorizontalAlign.Start)
        .padding(18)
        .backgroundColor('#F0F3E2')
        .border({ width: 1, color: '#D7DEBE' })
        .borderRadius(18)
      }
      if (this.message.role === 'user' &&
        (this.message.status === 'interrupted' || this.message.status === 'failed')) {
        Text(this.message.status === 'interrupted' ? '请求已中断，未自动重发' : '此次请求未成功，可重新提问')
          .fontSize(10)
          .fontColor(StudyColors.orange)
      }
    }
    .width('100%')
    .alignItems(this.message.role === 'user' ? HorizontalAlign.End : HorizontalAlign.Start)
    .margin({ bottom: 20 })
  }
}
