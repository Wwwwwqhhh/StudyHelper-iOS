import { iosCall } from './IOSBridge.js';


export async function prepareIOSQuestionImage(uri) {
  const image = await iosCall('prepareQuestionImage', { path: uri });
  const suffixes = { 'image/jpeg': 'jpg', 'image/png': 'png', 'image/gif': 'gif', 'image/webp': 'webp' };
  const suffix = typeof image?.mime === 'string' ? suffixes[image.mime] : undefined;
  if (!image || typeof image !== 'object' || typeof suffix !== 'string' || typeof image.base64 !== 'string' ||
      !image.base64.length || image.base64.length > Math.ceil(8 * 1024 * 1024 / 3) * 4) {
    throw Error('无法准备可用于 AI 识别的图片');
  }
  return { name: 'question-image.' + suffix, text: '', mime: image.mime, base64: image.base64 };
}
