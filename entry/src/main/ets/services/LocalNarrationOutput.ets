import { common } from '@kit.AbilityKit';
import fs from '@ohos.file.fs';
import { currentPlatform } from './CurrentPlatform';
import { localNarrationModelStore } from './LocalNarrationModel';

interface NarrationBackend {
  synthesize: (directory: string, text: string, path: string, speed: number) => Promise<void>;
  play: (path: string) => Promise<string>;
  stop: () => Promise<void>;
}

async function loadNarrationBackend(): Promise<NarrationBackend> {
  const platform = currentPlatform();
  if (platform === 'ios') {
    const native = await import('./IOSLocalSpeech.js');
    const backend: NarrationBackend = {
      synthesize: async (directory: string, text: string, path: string, rate: number): Promise<void> => {
      await native.synthesizeLocalNarration(directory, text, path, rate);
    },
      play: async (path: string): Promise<string> => {
        const result = await native.speechOutput.play(path);
        if (typeof result !== 'string') throw new Error('设备未返回播放状态');
        return result;
      },
      stop: async (): Promise<void> => { await native.speechOutput.stop(); }
    };
    return backend;
  }
  if (platform === 'android') {
    const native = await import('./AndroidLocalSpeech.js');
    const player = (await import('./AndroidVoiceChat')).speechOutput;
    const backend: NarrationBackend = {
      synthesize: async (directory: string, text: string, path: string, rate: number): Promise<void> => {
      await native.synthesizeLocalNarration(directory, text, path, rate);
    },
      play: (path: string): Promise<string> => player.play(path, true),
      stop: (): Promise<void> => player.stop()
    };
    return backend;
  }
  if (platform !== 'harmony') throw new Error('当前设备暂不支持本地朗读');
  const native = await import('./HarmonyLocalSpeech.js');
  const player = (await import('./HarmonyVoiceOutput')).speechOutput;
  const backend: NarrationBackend = {
    synthesize: async (directory: string, text: string, path: string, rate: number): Promise<void> => {
      await native.synthesizeLocalNarration(directory, text, path, rate);
    },
    play: (path: string): Promise<string> => player.play(path, true),
    stop: (): Promise<void> => player.stop()
  };
  return backend;
}

// Generated WAV files use signed little-endian PCM16. Limit gain to preserve peak headroom.
export function applyNarrationGain(wav: ArrayBuffer): boolean {
  if (wav.byteLength < 44) return false;
  const data: DataView = new DataView(wav);
  if (data.getUint32(0, true) !== 0x46464952 || data.getUint32(8, true) !== 0x45564157) return false;
  let pcm16: boolean = false;
  let start: number = 0;
  let end: number = 0;
  for (let offset: number = 12; offset + 8 <= wav.byteLength;) {
    const type: number = data.getUint32(offset, true);
    const length: number = data.getUint32(offset + 4, true);
    const payload: number = offset + 8;
    if (payload + length > wav.byteLength) return false;
    if (type === 0x20746d66 && length >= 16) {
      pcm16 = data.getUint16(payload, true) === 1 && data.getUint16(payload + 14, true) === 16;
    } else if (type === 0x61746164) {
      start = payload;
      end = payload + length;
      break;
    }
    offset = payload + length + (length % 2);
  }
  if (!pcm16 || start === end || (end - start) % 2 !== 0) return false;

  let peak: number = 0;
  let power: number = 0;
  let voiced: number = 0;
  for (let offset: number = start; offset < end; offset += 2) {
    const amplitude: number = Math.abs(data.getInt16(offset, true));
    peak = Math.max(peak, amplitude);
    if (amplitude >= 128) {
      power += amplitude * amplitude;
      voiced++;
    }
  }
  if (voiced === 0) return false;
  const rms: number = Math.sqrt(power / voiced);
  const gain: number = Math.min(3, 5500 / rms, 30000 / peak);
  if (gain <= 1.02) return false;
  for (let offset: number = start; offset < end; offset += 2) {
    data.setInt16(offset, Math.round(data.getInt16(offset, true) * gain), true);
  }
  return true;
}

async function raiseNarrationVolume(path: string): Promise<void> {
  const size: number = (await fs.stat(path)).size;
  if (size < 44 || size > 32 * 1024 * 1024) return;
  const wav: ArrayBuffer = new ArrayBuffer(size);
  const output: Uint8Array = new Uint8Array(wav);
  const input: fs.File = await fs.open(path, fs.OpenMode.READ_ONLY);
  try {
    // File reads may be short. Read bounded chunks without reallocating the whole remaining file.
    for (let offset: number = 0; offset < size;) {
      const chunk: ArrayBuffer = new ArrayBuffer(Math.min(65536, size - offset));
      const count: number = await fs.read(input.fd, chunk);
      if (count <= 0) throw new Error('本地朗读音频读取不完整');
      output.set(new Uint8Array(chunk, 0, count), offset);
      offset += count;
    }
  } finally { await fs.close(input); }
  if (!applyNarrationGain(wav)) return;

  const file: fs.File = await fs.open(path, fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
  try {
    for (let offset: number = 0; offset < size;) {
      const count: number = await fs.write(file.fd, wav.slice(offset, Math.min(size, offset + 65536)));
      if (count <= 0) throw new Error('本地朗读音频写入不完整');
      offset += count;
    }
  } finally { await fs.close(file); }
}

export class LocalNarrationOutput {
  private context: common.Context;
  private backend: NarrationBackend | undefined;
  private directory: string = '';
  private revision: number = 0;

  constructor(context: common.Context) { this.context = context; }

  async prepare(): Promise<void> {
    const revision: number = this.revision;
    const directory: string = await localNarrationModelStore.requireReady(this.context);
    const backend: NarrationBackend = this.backend ?? await loadNarrationBackend();
    if (revision !== this.revision) return;
    this.backend = backend;
    this.directory = directory;
  }

  async speak(text: string, rate: number): Promise<string> {
    const revision: number = this.revision;
    const backend: NarrationBackend | undefined = this.backend;
    if (backend === undefined || this.directory.length === 0) throw new Error('本地朗读尚未就绪');
    const path: string = this.context.cacheDir + '/local-narration-' + Date.now().toString() + '-' +
      Math.floor(Math.random() * 1000000000).toString() + '.wav';
    try {
      await backend.synthesize(this.directory, text, path, rate);
      if (revision !== this.revision) return 'cancelled';
      await raiseNarrationVolume(path);
      if (revision !== this.revision) return 'cancelled';
      return await backend.play(path);
    } catch (error) {
      if (revision !== this.revision) return 'cancelled';
      throw error as Error;
    } finally {
      try { await fs.unlink(path); } catch {}
    }
  }

  async stop(): Promise<void> {
    this.revision++;
    this.directory = '';
    await this.backend?.stop();
  }

  async dispose(): Promise<void> { await this.stop(); }
}
