import { WrongQuestionStore } from './WrongQuestionStore';

export function isManagedWrongQuestionImage(path: string): boolean {
  return /^file:\/\/\/[^?#\r\n]+\/wrong-question-images\/[A-Za-z0-9._-]+$/.test(path) && !path.includes('/../') && !path.includes('/./');
}
export async function drainWrongQuestionImages(store: WrongQuestionStore, remove: (path: string) => Promise<void>): Promise<number> {
  return store.cleanImages(async(path: string): Promise<void>=>{
    if(!isManagedWrongQuestionImage(path))throw new Error('Invalid managed image path');await remove(path);
  });
}
