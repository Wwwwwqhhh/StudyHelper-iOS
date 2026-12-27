import util from '@ohos.util';
import { iosCall, onIOSEvent } from './IOSBridge.js';
export function requestMicrophone() { return iosCall('microphonePermission'); }
let captureSequence = 0;
export function createIOSSpeechCapture() {
  let active, closing, stopping = Promise.resolve();
  const cleanup = session => {
    session.off?.(); session.offError?.();
    session.off = undefined; session.offError = undefined;
  };
  const deliver = (session, payload, listener) => {
    const frame = typeof payload === 'string' ? JSON.parse(payload) : payload;
    if (!frame || !Number.isSafeInteger(frame.sequence) || frame.sequence <= 0 || typeof frame.pcm !== 'string') {
      throw Error('音频帧编号或内容无效');
    }
    if (frame.sequence <= session.lastSequence) return;
    if (frame.sequence !== session.lastSequence + 1) throw Error('音频帧缺失，后续内容可能不完整');
    const bytes = new util.Base64Helper().decodeSync(frame.pcm);
    if (!bytes.length || bytes.length % 2) throw Error('无效的 PCM16 音频');
    listener(bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength));
    session.lastSequence = frame.sequence;
  };
  const stop = (session, onTail) => {
    if (active === session) active = undefined;
    if (!onTail) { session.cancelled = true; cleanup(session); }

    if (session.startSent && !session.stopTask) {
      session.closing = true; session.onTail = onTail; closing = session;
      const args = { token: session.token };
      if (onTail) args.afterSequence = session.lastSequence;
      session.stopTask = iosCall('captureStop', args).then(frames => {
        if (!onTail || session.cancelled) return;
        if (!Array.isArray(frames)) throw Error('iOS 录音尾帧交接失败');
        for (const frame of frames) {
          if (session.cancelled) break;
          deliver(session, frame, onTail);
        }
      }).finally(() => {
        cleanup(session); session.closing = false;
        if (closing === session) closing = undefined;
      });
      stopping = session.stopTask.catch(() => {});
    }
    return session.stopTask || Promise.resolve();
  };
  return {
    drainsOnStop: true,
    async start(listener, onError) {
      if (active) throw Error('已有录音正在进行');
      const session = { token: 'capture-' + Date.now() + '-' + (++captureSequence), lastSequence: 0 };
      active = session;
      const interrupted = message => {
        if (session.cancelled || session.failed || (active !== session && !session.closing)) return;
        session.failed = true;
        stop(session).catch(() => {});
        onError?.(message);
      };
      try {
        await stopping;
        if (active !== session) return;
        session.off = await onIOSEvent(session.token, payload => {
          if (session.cancelled || (active !== session && !session.closing)) return;
          try { deliver(session, payload, session.closing ? session.onTail : listener); }
          catch (error) { interrupted(error.message || '音频数据读取中断，后续内容可能缺失'); }
        });
        if (active !== session) { cleanup(session); return; }
        session.offError = await onIOSEvent(session.token + '-error', interrupted);
        if (active !== session) { cleanup(session); return; }
        session.startSent = true;
        await iosCall('captureStart', { token: session.token });
        if (active !== session) await iosCall('captureStop', { token: session.token });
      } catch (error) {
        await stop(session).catch(() => {});
        throw error;
      }
    },
    async stop(onTail) {
      if (active) await stop(active, onTail);
      else {
        if (closing) { closing.cancelled = true; cleanup(closing); }
        await stopping;
      }
    }
  };
}
