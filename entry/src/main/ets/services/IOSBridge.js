
import bridge from '@arkui-x.bridge';
let channel, registration, sequence = 0;
const requests = new Map();
const listeners = new Map();
const registrations = new Map();
const expiredRequests = new Map();
let closed = false;
async function callNative(method, payload) {

  return await channel.callMethod(method, payload);
}
function register(name, method) {
  if (!registrations.has(name)) {
    const pending = channel.registerMethod({ name, method }).catch(error => {
      registrations.delete(name);
      throw error;
    });
    registrations.set(name, pending);
  }
  return registrations.get(name);
}
function parsePayload(payload) {
  try {
    const value = JSON.parse(payload);
    return value && typeof value === 'object' && !Array.isArray(value) ? value : undefined;
  } catch { return undefined; }
}
async function ready() {
  if (closed) throw Error('iOS 原生页面已关闭，请重新打开应用');
  if (!channel) channel = bridge.createBridge('StudyHelperIOS');
  if (!registration) registration = Promise.all([
    register('iosResponse', payload => {
      const result = parsePayload(payload);
      if (!result || typeof result.id !== 'string' || typeof result.ok !== 'boolean') return '';
      const pending = requests.get(result.id);
      if (pending) {
        requests.delete(result.id);
        clearTimeout(pending.timer);
        result.ok ? pending.resolve(result.value) : pending.reject(Error(result.error || 'iOS 操作失败'));
      } else {
        const expired = expiredRequests.get(result.id);
        const operation = expired?.operation;
        expiredRequests.delete(result.id);

        if (operation === 'speechOpen' && result.ok && typeof result.value === 'string') {
          iosCall('speechClose', { handle: result.value }).catch(() => {});
        } else if (operation === 'speechPrepare' && result.ok) {
          iosCall('speechRelease').catch(() => {});
        } else if (operation === 'pickImage' && result.ok && typeof result.value === 'string' && expired.root) {

          iosCall('removeImage', { root: expired.root, path: result.value }).catch(() => {});
        }
      }
      return '';
    }),
    register('iosEvent', payload => {
      const event = parsePayload(payload);
      if (!event || typeof event.topic !== 'string') return '';
      if (event.topic === '__bridgeClosed') {
        closed = true;
        const error = Error('iOS 原生页面已关闭，请重新打开应用');
        for (const pending of requests.values()) { clearTimeout(pending.timer); pending.reject(error); }
        requests.clear(); expiredRequests.clear();
        const callbacks = Array.from(listeners.entries());
        listeners.clear();

        for (const [topic, callback] of callbacks) if (topic.endsWith('-error')) {
          try { callback(error.message); } catch {}
        }
        return '';
      }
      try { listeners.get(event.topic)?.(event.value); }
      catch { console.warn('iOS event listener failed'); }
      return '';
    })
  ]).catch(error => { registration = undefined; throw error; });
  await registration;
  if (closed) throw Error('iOS 原生页面已关闭，请重新打开应用');
}
export async function iosCall(operation, args = {}, timeoutMs = 60000) {
  await ready();
  const id = String(++sequence);
  const payload = JSON.stringify({ id, operation, args });
  const cleanupRoot = typeof args.root === 'string' ? args.root : undefined;
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => {
      requests.delete(id);
      expiredRequests.set(id, { operation, root: cleanupRoot });

      if (expiredRequests.size > 64) expiredRequests.delete(expiredRequests.keys().next().value);

      callNative('cancelRequest', id).catch(() => {});
      reject(Error('iOS 操作超时，请重试'));
    }, timeoutMs);
    requests.set(id, { resolve, reject, timer });
    callNative('request', payload).then(result => {
      if (result !== 'accepted') throw Error('iOS 原生桥拒绝了请求');
    }).catch(error => {
      const pending = requests.get(id);
      if (pending) { requests.delete(id); clearTimeout(timer); reject(error); }
    });
  });
}
export async function onIOSEvent(topic, listener) {
  await ready();
  listeners.set(topic, listener);
  return () => { if (listeners.get(topic) === listener) listeners.delete(topic); };
}
