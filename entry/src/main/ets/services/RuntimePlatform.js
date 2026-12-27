
export function resolveRuntimePlatform(osFullName) {
  const name = String(osFullName || '').trim().toLowerCase();
  if (/^android(?:\b|\d)/.test(name)) return 'android';
  if (/^(ios|ipados|iphone os)(?:\b|\d)/.test(name)) return 'ios';
  if (/^(harmonyos|openharmony)(?:\b|\d)/.test(name)) return 'harmony';
  return 'unsupported';
}
export function requireRuntimePlatform(platform) {
  if (platform !== 'android' && platform !== 'harmony' && platform !== 'ios') {
    throw new Error('当前平台尚未适配，不能加载其他平台的原生模块');
  }
  return platform;
}
