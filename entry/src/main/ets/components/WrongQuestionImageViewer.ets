import { WrongQuestionImageTransform, WrongQuestionImageTransformSnapshot } from '../services/WrongQuestionImageTransform';

@Component
export struct WrongQuestionImageViewer {
  @Prop path: string = '';
  onClose: () => void = () => {};
  @State private imagePose: WrongQuestionImageTransformSnapshot = {scale:1,rotation:0,x:0,y:0};
  private gestures: WrongQuestionImageTransform = new WrongQuestionImageTransform();

  private update(): void {this.imagePose=this.gestures.snapshot();}
  private endGesture(): void {this.gestures.endGesture(Date.now());}

  build() {
    Stack({alignContent:Alignment.Center}) {
      Image(this.path).width('100%').height('100%').objectFit(ImageFit.Contain)
        .draggable(false)
        .scale({x:this.imagePose.scale,y:this.imagePose.scale})
        .rotate({angle:this.imagePose.rotation})
        .translate({x:this.imagePose.x,y:this.imagePose.y})
        .accessibilityText('全屏图片，双指缩放旋转，单指拖动，轻点关闭')
        .hitTestBehavior(HitTestMode.None)
    }.width('100%').height('100%').backgroundColor('#000000').clip(true)
      .gesture(
        GestureGroup(GestureMode.Exclusive,
          GestureGroup(GestureMode.Parallel,
            PanGesture({fingers:1,direction:PanDirection.All,distance:5})
              .onActionStart(()=>{this.gestures.beginPan();})
              .onActionUpdate((event: GestureEvent)=>{this.gestures.pan(event.offsetX,event.offsetY);this.update();})
              .onActionEnd(()=>{this.endGesture();})
              .onActionCancel(()=>{this.endGesture();}),
            PinchGesture({fingers:2,distance:3})
              .onActionStart(()=>{this.gestures.beginPinch();})
              .onActionUpdate((event: GestureEvent)=>{this.gestures.pinch(event.scale);this.update();})
              .onActionEnd(()=>{this.endGesture();})
              .onActionCancel(()=>{this.endGesture();}),
            RotationGesture({fingers:2,angle:1})
              .onActionStart(()=>{this.gestures.beginRotation();})
              .onActionUpdate((event: GestureEvent)=>{this.gestures.rotate(event.angle);this.update();})
              .onActionEnd(()=>{this.endGesture();})
              .onActionCancel(()=>{this.endGesture();})
          ),
          TapGesture({count:1,fingers:1,distanceThreshold:5})
            .onAction(()=>{if(this.gestures.canCloseOnTap(1,Date.now()))this.onClose();})
        )
      )
  }
}
