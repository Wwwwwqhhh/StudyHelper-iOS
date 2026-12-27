import { requireRuntimePlatform } from './RuntimePlatform.js';
export async function pickWrongQuestionImage(context,platform,camera) {
  requireRuntimePlatform(platform);
  const api=platform==='ios'?await import('./IOSWrongQuestionImages.js'):
    platform==='android'?await import('./AndroidWrongQuestionImages.js'):await import('./HarmonyWrongQuestionPicker.js');
  return api.pickImage(context,camera);
}
export async function removeWrongQuestionImage(context,platform,path) {
  requireRuntimePlatform(platform);
  const api=platform==='ios'?await import('./IOSWrongQuestionImages.js'):
    platform==='android'?await import('./AndroidWrongQuestionImages.js'):await import('./HarmonyWrongQuestionImages.js');
  await api.removeImage(context,path);
}
export async function backgroundStudyHelper(context,platform) {
  requireRuntimePlatform(platform);
  if(platform==='ios'){const api=await import('./IOSWrongQuestionImages.js');await api.backgroundApp();}
  else if(platform==='android'){ const api=await import('./AndroidWrongQuestionImages.js');await api.backgroundApp(); }
  else if(platform==='harmony') await context.moveAbilityToBackground();
}
