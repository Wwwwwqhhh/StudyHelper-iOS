import { WrongQuestionContent } from '../models/WrongQuestionModels';
import { StudyColors } from '../theme/StudyTheme';
import { MarkdownMessage } from './MarkdownMessage';
import { hasRichChatText } from '../services/ChatMathService';
@Component
export struct WrongQuestionContentView {
  @Prop content: WrongQuestionContent = {text:'',images:[]};
  onImage: (path: string) => void = () => {};
  build() {
    Column({space:14}) {
      if(this.content.text.length) {
        if(hasRichChatText(this.content.text)) {
          MarkdownMessage({text:this.content.text,embedded:true})
        } else {
          Text(this.content.text).fontSize(16).fontColor(StudyColors.ink).lineHeight(26).width('100%').copyOption(CopyOptions.InApp)
        }
      }
      ForEach(this.content.images,(path: string)=>{
        Image(path).width('100%').height(280).objectFit(ImageFit.Contain).borderRadius(12).accessibilityText('图片，轻点放大')
          .onClick(()=>{this.onImage(path);})
      },(path: string): string=>path)
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
