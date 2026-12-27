
let cancellation: (() => void) | undefined = undefined;
let preparation: (() => void) | undefined = undefined;
let releaseModel: (() => void) | undefined = undefined;
let voicePause: (() => void) | undefined = undefined;
let voiceResume: (() => void) | undefined = undefined;
let voiceEnd: (() => void) | undefined = undefined;
let voiceOwnsModel: (() => boolean) | undefined = undefined;
// Page visibility and ability foreground state are independent. Closing a sheet
// while the ability is hidden must never reopen the microphone.
let voiceForeground: boolean = true;
let nativeVoiceForeground: boolean = true;
export function voiceAppIsForeground(): boolean { return voiceForeground&&nativeVoiceForeground; }
export function setNativeVoiceForeground(visible: boolean): void {
  nativeVoiceForeground=visible;
  if(voiceAppIsForeground())voiceResume?.();else voicePause?.();
}
export function registerVoiceChatLifecycle(pause: () => void, resume: () => void, end: () => void, ownsModel: () => boolean): () => void {
  voicePause=pause;voiceResume=resume;voiceEnd=end;voiceOwnsModel=ownsModel;
  if(!voiceAppIsForeground())pause();
  return () => {
    if(voicePause===pause){voicePause=undefined;voiceResume=undefined;voiceEnd=undefined;voiceOwnsModel=undefined;}
  };
}
export function voiceChatOwnsModel(): boolean { return voiceOwnsModel?.()===true; }
export function pauseVisibleVoiceChat(): void { voicePause?.(); }
export function suspendActiveVoiceChat(): void { voiceForeground=false;voicePause?.(); }
export function resumeActiveVoiceChat(): void { voiceForeground=true;if(voiceAppIsForeground())voiceResume?.(); }
export function endActiveVoiceChat(): void { voiceForeground=false;voiceEnd?.(); }

export function registerSpeechPreparation(prepare: () => void, release: () => void): () => void {
  preparation = prepare;
  releaseModel = release;
  return () => {

    if (preparation === prepare) { preparation = undefined; releaseModel = undefined; }
  };
}

export function prepareActiveSpeech(): void { if(voiceAppIsForeground()){preparation?.();voiceResume?.();} }
export function registerSpeechCancellation(callback: () => void): () => void {
  cancellation = callback;
  return () => { if (cancellation === callback) cancellation = undefined; };
}
export function cancelActiveSpeech(onlyWhenRecording: boolean = false): boolean {

  const active: (() => void) | undefined = cancellation;
  if (onlyWhenRecording && active === undefined) return false;
  active?.();
  if(!voiceChatOwnsModel())releaseModel?.();
  return active !== undefined;
}
