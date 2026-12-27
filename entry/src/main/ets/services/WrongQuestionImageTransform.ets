export interface WrongQuestionImageTransformSnapshot {
  scale: number;
  rotation: number;
  x: number;
  y: number;
}

// The gesture offsets are relative to each recognizer's start, not the last frame.
// Keep independent baselines so simultaneous pinch and rotation cannot overwrite one another.
export class WrongQuestionImageTransform {
  private scale: number = 1;
  private rotation: number = 0;
  private x: number = 0;
  private y: number = 0;
  private startScale: number = 1;
  private startRotation: number = 0;
  private startX: number = 0;
  private startY: number = 0;
  private activeGestures: number = 0;
  private suppressTapUntil: number = -1;

  snapshot(): WrongQuestionImageTransformSnapshot {
    return {scale:this.scale,rotation:this.rotation,x:this.x,y:this.y};
  }
  beginPan(): void {this.startX=this.x;this.startY=this.y;this.activeGestures++;}
  beginPinch(): void {this.startScale=this.scale;this.activeGestures++;}
  beginRotation(): void {this.startRotation=this.rotation;this.activeGestures++;}
  pan(x: number,y: number): void {
    if(!Number.isFinite(x)||!Number.isFinite(y))return;
    this.x=this.startX+x;this.y=this.startY+y;
  }
  pinch(scale: number): void {
    if(!Number.isFinite(scale)||scale<=0)return;
    this.scale=Math.min(8,Math.max(0.25,this.startScale*scale));
  }
  rotate(angle: number): void {
    if(Number.isFinite(angle))this.rotation=this.startRotation+angle;
  }
  endGesture(now: number): void {
    this.activeGestures=Math.max(0,this.activeGestures-1);
    this.suppressTapUntil=now+250;
  }
  canCloseOnTap(fingers: number,now: number): boolean {
    return fingers===1&&this.activeGestures===0&&now>this.suppressTapUntil;
  }
}
