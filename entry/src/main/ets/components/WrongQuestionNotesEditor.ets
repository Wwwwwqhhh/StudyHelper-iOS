import { StudyColors } from '../theme/StudyTheme';
import { WrongQuestionDisclosure } from './WrongQuestionDisclosure';
import { IconButton } from './IconButton';
import { MarkdownMessage } from './MarkdownMessage';
import { hasRichChatText } from '../services/ChatMathService';

@Component
export struct WrongQuestionNotesEditor {
  @Prop title: string = '备注';
  @Prop text: string = '';
  @Prop status: string = '';
  @Prop editing: boolean = false;
  @Prop expanded: boolean = false;
  @Prop busy: boolean = false;
  onToggle: () => void = () => {};
  onEdit: () => void = () => {};
  onText: (text: string) => void = () => {};
  onFlush: () => void = () => {};
  build() {
    Column({space:8}) {
      Row({space:8}) {
        WrongQuestionDisclosure({title:this.title,expanded:this.expanded,busy:this.busy,onToggle:this.onToggle})
        IconButton({icon:$r('app.media.icon_edit'),iconSize:18,label:'编辑'+this.title,isEnabled:!this.busy,onAction:this.onEdit})
        Blank()
        if(this.status) {
          Text(this.status==='saved'?'已保存':this.status==='error'?'自动保存失败':this.status==='saving'?'保存中…':'等待自动保存…')
            .fontSize(11).fontColor(this.status==='error'?StudyColors.orange:StudyColors.muted)
        }
      }.width('100%')
      if(this.expanded) {
        if(this.editing) {
          TextArea({text:this.text,placeholder:'填写'+this.title+'，修改后自动保存'})
            .height(130).width('100%').fontSize(14).backgroundColor(StudyColors.paper).borderRadius(12)
            .enabled(!this.busy).onChange(this.onText).onBlur(this.onFlush)
          if(hasRichChatText(this.text)) {
            Text('排版预览').fontSize(12).fontColor(StudyColors.muted)
            MarkdownMessage({text:this.text,embedded:true})
          }
          if(this.status==='error') {Text('内容已保留，继续修改或离开时会重试。').fontSize(12).fontColor(StudyColors.orange).width('100%')}
        } else if(hasRichChatText(this.text)) {
          MarkdownMessage({text:this.text,embedded:true})
        } else {Text(this.text||'尚未填写'+this.title).fontSize(14).fontColor(StudyColors.muted).width('100%')}
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
