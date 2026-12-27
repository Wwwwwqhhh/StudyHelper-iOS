import { StudyColors } from '../theme/StudyTheme';


@Component
export struct WrongQuestionSortControl {
  @Prop timeType: string = 'lastAnsweredAt';
  @Prop ascending: boolean = true;
  @Prop busy: boolean = false;
  @State private menuOpen: boolean = false;
  onSelectTime: (type: string) => void = () => {};
  onToggleDirection: () => void = () => {};
  private label(): string {return this.timeType==='uploadedAt'?'上传时间':this.timeType==='lastWrongAt'?'上次做错时间':'上次做题时间';}
  private choose(type: string): void {this.menuOpen=false;this.onSelectTime(type);}
  @Builder
  timeMenu() {
    Menu() {
      MenuItem({content:'上传时间'}).contentFont({size:14}).onClick(()=>this.choose('uploadedAt'))
      MenuItem({content:'上次做题时间'}).contentFont({size:14}).onClick(()=>this.choose('lastAnsweredAt'))
      MenuItem({content:'上次做错时间'}).contentFont({size:14}).onClick(()=>this.choose('lastWrongAt'))
    }
  }
  build() {
    Row() {
      Button({type:ButtonType.Normal}) {
        Row({space:8}) {
          Text(this.label()).fontSize(13).fontColor(StudyColors.forest).maxLines(1).layoutWeight(1)
          Image($r('app.media.icon_chevron_down')).width(16).height(16).rotate({angle:this.menuOpen?180:0})
        }.width('100%')
      }.width(150).height(40).padding({left:12,right:10}).borderRadius(0).backgroundColor(Color.Transparent)
        .enabled(!this.busy).accessibilityText(this.label()+'，'+(this.menuOpen?'收起时间选项':'展开时间选项'))
        .onClick(()=>{this.menuOpen=!this.menuOpen;})
        .bindMenu(this.menuOpen,this.timeMenu,{placement:Placement.BottomLeft,
          onAppear:()=>{this.menuOpen=true;},onDisappear:()=>{this.menuOpen=false;}})
      Divider().vertical(true).strokeWidth('1px').height('100%').color(StudyColors.line)
      Button({type:ButtonType.Normal}) {
        Image($r('app.media.icon_sort_up')).width(21).height(21).rotate({angle:this.ascending?0:180})
      }.width(43).height(40).padding(0).borderRadius(0).backgroundColor(Color.Transparent).enabled(!this.busy)
        .accessibilityText(this.ascending?'当前升序，点击切换为降序':'当前降序，点击切换为升序').onClick(this.onToggleDirection)
    }.height(42).width(195).backgroundColor(StudyColors.surface).border({width:'1px',color:StudyColors.line})
      .borderRadius(15).clip(true)
  }
}
