import { StudyColors } from '../theme/StudyTheme';
import { wrongQuestionShortTitle } from '../models/WrongQuestionModels';


const FOLDER_THEME_FILTER: ColorFilter = new ColorFilter([
  0.347, 0.284, 0.418, 0, 0,
  0.997, -0.420, 0.393, 0, 0,
  0.810, -0.400, 0.441, 0, 0,
  0, 0, 0, 1, 0
]);

@Component
export struct WrongQuestionFolderCard {
  @Prop folderId: number = 0;
  @Prop name: string = '';
  @Prop count: number = 0;
  @Prop source: string = 'manual';
  @Prop busy: boolean = false;
  @State private menuOpen: boolean = false;
  onOpen: (id: number) => void = () => {};
  onRename: (id: number,name: string) => void = () => {};
  onDelete: (id: number) => void = () => {};
  private folderIcon(): Resource {
    if(this.count===0)return $r('app.media.wrong_folder_empty');
    if(this.count===1)return $r('app.media.wrong_folder_single');
    if(this.count===2)return $r('app.media.wrong_folder_two');
    if(this.count<=10)return $r('app.media.wrong_folder_medium');
    return $r('app.media.wrong_folder_full');
  }
  @Builder
  folderMenu() {
    Menu() {
      MenuItem({content:'改名'}).contentFont({size:14}).onClick(()=>{this.menuOpen=false;this.onRename(this.folderId,this.name);})
      if(this.source==='manual') {
        MenuItem({content:'删除',startIcon:$r('app.media.icon_trash_red')}).contentFont({size:14}).contentFontColor(StudyColors.orange)
          .onClick(()=>{this.menuOpen=false;this.onDelete(this.folderId);})
      }
    }
  }
  build() {
    Row({space:6}) {
      Image(this.folderIcon()).width(58).height(58).objectFit(ImageFit.Contain).margin({right:8})
        .colorFilter(FOLDER_THEME_FILTER)
      Column({space:6}) {
        Text(wrongQuestionShortTitle(this.name)).fontSize(17).fontColor(StudyColors.ink)
        Text(this.count.toString()+' 道错题'+(this.source==='chaoxing'?' · 学习通':'')).fontSize(11).fontColor(StudyColors.muted)
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      Button({type:ButtonType.Normal}) {
        Image($r('app.media.icon_more_vertical')).width(21).height(21)
      }.width(42).height(42).padding(0).backgroundColor(StudyColors.surface)
        .border({width:1,color:StudyColors.line}).borderRadius(15).clip(true)
        .accessibilityText(this.name+'，更多操作').enabled(!this.busy)
        .onTouch((event: TouchEvent)=>{event.stopPropagation();})
        .onClick(()=>{this.menuOpen=!this.menuOpen;})
        .bindMenu(this.menuOpen,this.folderMenu,{placement:Placement.BottomRight,onDisappear:()=>{this.menuOpen=false;}})
      Text('›').fontSize(24).fontColor(StudyColors.muted)
    }.padding({left:17,right:17}).width('100%').height(84).borderRadius(16).backgroundColor(StudyColors.surface)
      .enabled(!this.busy).accessibilityText(this.name+'，'+this.count.toString()+'道错题')
      .onClick(()=>this.onOpen(this.folderId))
  }
}
