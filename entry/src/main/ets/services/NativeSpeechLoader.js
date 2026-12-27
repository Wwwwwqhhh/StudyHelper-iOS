import { requireRuntimePlatform } from './RuntimePlatform.js';


import { createLocalSpeechRuntime } from './LocalSpeechSession.js';

let runtime, loading, runtimePlatform, revision = 0;
async function loadRuntime(platform) {
  requireRuntimePlatform(platform);
  if (runtimePlatform && runtimePlatform !== platform) throw Error('平台已变化，请重新启动应用后加载语音引擎');
  runtimePlatform = platform;
  if (!loading) loading = (async () => {
    const implementation = platform === 'ios' ? await import('./IOSLocalSpeech.js') :
      platform === 'android' ? await import('./AndroidLocalSpeech.js') : await import('./HarmonyLocalSpeech.js');
    runtime = createLocalSpeechRuntime(implementation.localBackend);
    return runtime;
  })().catch(error => { loading = undefined; runtimePlatform = undefined; throw error; });
  return loading;
}

export async function loadSystemSpeech(platform, directory) {
  return (await loadRuntime(platform)).createSession(directory);
}

export async function prepareLocalSpeech(platform, directory) {
  const generation = revision;
  const engine = await loadRuntime(platform);
  if (generation === revision) await engine.prepare(directory);
}

export async function releaseLocalSpeech() {

  revision++;
  if (runtime) await runtime.release();
}
