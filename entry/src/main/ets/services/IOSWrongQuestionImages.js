import { iosCall } from './IOSBridge.js';
export async function pickImage(context, camera) {
  return iosCall('pickImage', { camera, root: context.filesDir }, 600000);
}
export function removeImage(context, path) {
  return iosCall('removeImage', { root: context.filesDir, path });
}
export function backgroundApp() {

  return iosCall('back');
}
