
import bridge from '@arkui-x.bridge';

let channel;
let registration;
let pending;
let sequence = 0;

export async function pickFile() {
  if (!channel) channel = bridge.createBridge('StudyHelperChatAttachment');
  if (!registration) {
    registration = channel.registerMethod({ name: 'chatAttachmentResult', method: (id, status, name, text) => {
      if (pending?.id !== id) return '';

      const request = pending;
      pending = undefined;
      if (status === 'error') request.reject(new Error(text));
      else request.resolve(status === 'cancelled' ? null :
        status === 'binary' ? { name, text: '', base64: text } : { name, text });
      return '';
    }}).catch(error => { registration = undefined; throw error; });
  }
  await registration;
  if (pending) throw new Error('已有文件选择正在进行');
  const id = String(++sequence);
  return new Promise((resolve, reject) => {
    pending = { id, resolve, reject };
    channel.callMethod('openChatAttachment', id).catch(() => {
      if (pending?.id !== id) return;
      pending = undefined;
      reject(new Error('无法打开系统文件选择器'));
    });
  });
}
