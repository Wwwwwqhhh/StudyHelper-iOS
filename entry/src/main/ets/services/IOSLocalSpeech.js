import util from '@ohos.util';
import { iosCall } from './IOSBridge.js';
export const localBackend = {
  prepare(directory) { return iosCall('speechPrepare', { directory }, 120000); },
  release() { return iosCall('speechRelease'); },
  open(directory) { return iosCall('speechOpen', { directory }, 120000); },
  accept(handle, bytes, final) {
    const pcm = bytes.length ? new util.Base64Helper().encodeToStringSync(bytes) : '';
    return iosCall('speechAccept', { handle, pcm, final });
  },
  close(handle) { return iosCall('speechClose', { handle }); }
};


export function synthesizeLocalNarration(directory, text, path, speed) {
  return iosCall('speechSynthesize', { directory, text, path, speed }, 120000);
}
export const speechOutput = {
  play(path) { return iosCall('narrationPlay', { path }, 180000); },
  stop() { return iosCall('narrationStop'); }
};
