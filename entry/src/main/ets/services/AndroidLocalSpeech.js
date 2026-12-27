
import bridge from '@arkui-x.bridge';
import util from '@ohos.util';

let channel, ready, sequence = 0;
const operations = new Map();
async function prepare() {
  if (!channel) channel = bridge.createBridge('StudyHelperLocalSpeech');
  if (!ready) ready = channel.registerMethod({ name: 'localSpeechResponse', method: (id, success, value) => {
    const operation = operations.get(id);
    if (operation) { operations.delete(id); success ? operation.resolve(value) : operation.reject(Error(value)); }
    return '';
  }}).catch(error => { ready = undefined; throw error; });
  await ready;
}
async function call(method, ...args) {
  await prepare();
  const id = 'local-' + (++sequence);
  return new Promise((resolve, reject) => {
    operations.set(id, { resolve, reject });
    channel.callMethod(method, id, ...args).catch(error => { operations.delete(id); reject(error); });
  });
}
export const localBackend = {
  prepare(directory) { return call('prepare', directory); },
  release() { return call('releaseModel'); },
  open(directory) { return call('open', directory); },
  accept(handle, bytes, final) {
    const encoded = bytes.length ? new util.Base64Helper().encodeToStringSync(bytes) : '';
    return call('accept', handle, encoded, final);
  },
  close(handle) { return call('close', handle); }
};


export function synthesizeLocalNarration(directory, text, path, speed) {
  return call('synthesize', directory, text, path, speed.toString());
}
