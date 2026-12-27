export interface IOSQuestionImage {
  name: string;
  text: string;
  mime: string;
  base64: string;
}
export declare function prepareIOSQuestionImage(uri: string): Promise<IOSQuestionImage>;
