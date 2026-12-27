import { WrongQuestionContent } from '../models/WrongQuestionModels';
import { StudyColors } from '../theme/StudyTheme';


@Component
export struct WrongQuestionContentEditor {
  @Prop content: WrongQuestionContent = {text:'',images:[]};
  @Prop status: string = '';
  @Prop busy: boolean = false;
  onText: (text: string) => void = () => {};
  onFlush: () => void = () => {};
  onPick: (camera: boolean,replace: string) => void = () => {};
  onRemove: (path: string) => void = () => {};
  onImage: (path: string) => void = () => {};
  @Builder
  imageButton(label: string,action: () => void) {
    Button(label,{type:ButtonType.Normal}).fontSize(12).height(34).fontColor(StudyColors.forest)
      .backgroundColor('#EBEEE3').borderRadius(10).enabled(!this.busy).onClick(action)
  }
  build() {
    Column({space:8}) {
      TextArea({text:this.content.text,placeholder:'修改文字，修改后自动保存'})
        .height(140).width('100%').fontSize(14).backgroundColor(StudyColors.paper).borderRadius(12)
        .enabled(!this.busy).onChange(this.onText).onBlur(this.onFlush)
      Row({space:8}) {
        this.imageButton('拍照添加',()=>{this.onPick(true,'');})
        this.imageButton('相册添加',()=>{this.onPick(false,'');})
      }.width('100%')
      ForEach(this.content.images,(path: string)=>{
        Image(path).width('100%').height(180).objectFit(ImageFit.Contain).borderRadius(12).onClick(()=>{this.onImage(path);})
        Row({space:8}) {
          this.imageButton('拍照替换',()=>{this.onPick(true,path);})
          this.imageButton('相册替换',()=>{this.onPick(false,path);})
          this.imageButton('删除',()=>{this.onRemove(path);})
        }.width('100%')
      },(path: string): string=>path)
      if(this.status) {
        Text(this.status==='error'?'自动保存失败，请检查题目非空并重试':this.status==='saved'?'已保存':this.status==='saving'?'保存中…':'等待自动保存…')
          .fontSize(12).fontColor(this.status==='error'?StudyColors.orange:StudyColors.muted).onClick(this.onFlush)
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
