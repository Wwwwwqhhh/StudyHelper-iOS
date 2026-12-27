import { WrongQuestion, WrongQuestionInput } from '../models/WrongQuestionModels';
import { WrongQuestionStore } from './WrongQuestionStore';
import { isManagedWrongQuestionImage } from './WrongQuestionImageService';


export async function saveAIWrongQuestion(store: WrongQuestionStore,folderId: number,input: WrongQuestionInput): Promise<WrongQuestion> {
  const images: string[]=input.content.images.concat(input.answerImages||[],input.initialAnswer?.images||[]);
  if(images.some((path: string): boolean=>!isManagedWrongQuestionImage(path)))throw new Error('请先将图片保存到错题本私有目录');
  return store.createQuestion(folderId,input);
}
