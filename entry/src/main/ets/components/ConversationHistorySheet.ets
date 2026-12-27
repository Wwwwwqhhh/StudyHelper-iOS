
import { StudySession } from '../models/StudyPersistenceModels';
import { StudyColors } from '../theme/StudyTheme';
import { EmptyState } from './EmptyState';

@Component
export struct ConversationHistorySheet {
  @Prop sessions: StudySession[] = [];
  @Prop activeId: string = '';
  @Prop busy: boolean = false;
  onOpen: (id: string) => void = (id: string) => {};
  onDelete: (id: string) => void = (id: string) => {};
  onClose: () => void = () => {};

  private dateLabel(time: number): string {
    const date: Date = new Date(time);
    return (date.getMonth() + 1).toString() + '月' + date.getDate().toString() + '日 ' +
      date.getHours().toString().padStart(2, '0') + ':' + date.getMinutes().toString().padStart(2, '0');
  }

  build() {
    Column({ space: 12 }) {
      Row() {
        Column({ space: 5 }) {
          Text('历史会话')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(StudyColors.ink)
          Text('仅保存在当前设备').fontSize(12).fontColor('#56675E')
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        Button('关闭', { type: ButtonType.Normal })
          .fontSize(12)
          .fontColor(StudyColors.forest)
          .backgroundColor(StudyColors.surface).border({ width: 1, color: StudyColors.line }).borderRadius(12)
          .height(40).id('chat-history-close')
          .onClick(this.onClose)
      }
      .width('100%')
      Divider().color(StudyColors.line)
      Scroll() {
        Column({ space: 10 }) {
          ForEach(this.sessions, (session: StudySession) => {
            Row({ space: 10 }) {
              Button({ type: ButtonType.Normal }) {
                Column({ space: 7 }) {
                  Text((session.tutoring ? (session.chatMode === 'exam' ? '考前复习 · ' : '深度学习 · ') : '') + session.title)
                    .fontSize(15)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(StudyColors.ink)
                    .maxLines(2)
                  Text(this.dateLabel(session.updatedAt) + ' · ' +
                    (session.mode === 'cloud' ? '云端问答' : '模拟对话') + ' · ' +
                    session.messageCount.toString() + ' 条')
                    .fontSize(10)
                    .fontColor(StudyColors.muted)
                  if (session.id === this.activeId) {
                    Text('当前会话')
                      .fontSize(10)
                      .fontColor(StudyColors.forest)
                  }
                }
                .alignItems(HorizontalAlign.Start)
                .width('100%')
              }
              .layoutWeight(1)
              .padding(15)
              .backgroundColor(session.id === this.activeId ? '#EBEEE1' : StudyColors.surface)
              .borderRadius(14)
              .id('session-open-' + session.id)
              .accessibilityText('打开会话：' + session.title)
              .enabled(!this.busy)
              .onClick(() => this.onOpen(session.id))
              Button('删除', { type: ButtonType.Normal })
                .fontSize(11)
                .fontColor(StudyColors.orange)
                .backgroundColor('#F4EBE0')
                .height(38)
                .id('session-delete-' + session.id)
                .accessibilityText('删除会话：' + session.title)
                .enabled(!this.busy)
                .onClick(() => this.onDelete(session.id))
            }
            .width('100%')
          }, (session: StudySession) => session.id + '-' + session.updatedAt.toString())
          if (this.sessions.length === 0) {
            EmptyState({ title: '还没有留下对话。', description: '开始一段新对话，记录会自动保存在本机。' })
          }
        }
        .width('100%')
      }
      .width('100%')
      .layoutWeight(1).align(Alignment.Top)
      .scrollBar(BarState.Auto)
    }
    .width('100%').height('100%')
    .padding(16)
    .backgroundColor(StudyColors.paper)
    .borderRadius({ topRight: 20, bottomRight: 20 })
  }
}
