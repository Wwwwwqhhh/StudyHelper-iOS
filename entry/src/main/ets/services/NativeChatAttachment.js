import { requireRuntimePlatform } from './RuntimePlatform.js';

export async function pickChatAttachment(context, platform) {
  const picker = requireRuntimePlatform(platform) === 'ios' ? await import('./IOSChatAttachment.js') :
    platform === 'android' ? await import('./AndroidChatAttachment.js') : await import('./HarmonyChatAttachment.js');
  return picker.pickFile(context);
}
