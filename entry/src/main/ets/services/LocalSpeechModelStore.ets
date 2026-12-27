import { common } from '@kit.AbilityKit';
import fs from '@ohos.file.fs';
import hash from '@ohos.file.hash';
import http from '@ohos.net.http';
import { LOCAL_SPEECH_SOURCES, LOCAL_SPEECH_FILES, LOCAL_SPEECH_VERSION,
  LocalSpeechFile, validLocalSpeechFile } from './LocalSpeechModel';

export interface LocalSpeechDownloadState {
  phase: string;
  received: number;
  error: string;
}


export interface LocalModelDownloadProfile {
  version: string;
  sources: string[];
  files: LocalSpeechFile[];
  missingMessage: string;
}

const PARA_FORMER_PROFILE: LocalModelDownloadProfile = {
  version: LOCAL_SPEECH_VERSION, sources: LOCAL_SPEECH_SOURCES, files: LOCAL_SPEECH_FILES,
  missingMessage: '请先在右上角语音识别设置中下载 Paraformer 本地模型，或选择云端识别'
};

export class LocalSpeechModelStore {
  private state: LocalSpeechDownloadState = { phase: 'idle', received: 0, error: '' };
  private listeners: ((state: LocalSpeechDownloadState) => void)[] = [];
  private cancelled: boolean = false;
  private running: Promise<void> | undefined = undefined;
  private rejectDownload: (() => void) | undefined = undefined;

  private profile: LocalModelDownloadProfile;

  constructor(profile: LocalModelDownloadProfile = PARA_FORMER_PROFILE) { this.profile = profile; }

  directory(context: common.Context): string { return context.filesDir + '/' + this.profile.version; }

  observe(listener: (state: LocalSpeechDownloadState) => void): () => void {
    this.listeners.push(listener);
    listener(this.state);
    return () => { this.listeners = this.listeners.filter(item => item !== listener); };
  }

  private publish(phase: string, received: number, error: string = ''): void {
    this.state = { phase: phase, received: received, error: error };
    this.listeners.forEach(listener => listener(this.state));
  }

  private async installed(path: string, file: LocalSpeechFile): Promise<boolean> {

    try {
      const size: number = (await fs.stat(path)).size;
      const marker: string = await fs.readText(path + '.verified');
      if (file.sha256.length > 0) return size === file.size && marker === file.sha256;
      return size > 0 && size <= file.size && new RegExp('^' + size.toString() + ':[0-9a-f]{64}$').test(marker);
    } catch { return false; }
  }

  async ready(context: common.Context): Promise<boolean> {
    const directory: string = this.directory(context);
    for (const file of this.profile.files) {


      if (!await this.installed(directory + '/' + file.name, file)) return false;
    }
    return true;
  }

  async requireReady(context: common.Context): Promise<string> {


    if (!await this.ready(context)) throw new Error(this.profile.missingMessage);
    return this.directory(context);
  }

  download(context: common.Context): Promise<void> {


    if (this.running !== undefined) return this.running;
    this.cancelled = false;
    this.running = this.install(context).finally(() => { this.running = undefined; });
    return this.running;
  }

  cancel(): void {
    this.cancelled = true;
    this.rejectDownload?.();
  }

  private async remove(path: string): Promise<void> {
    try { if (await fs.access(path)) await fs.unlink(path); } catch {}
  }

  private async install(context: common.Context): Promise<void> {
    const directory: string = this.directory(context);
    let completed: number = 0;
    this.publish('downloading', 0);
    try {


      if (!await fs.access(directory)) await fs.mkdir(directory);
      for (const file of this.profile.files) {


        if (this.cancelled) throw new Error('下载已取消，可稍后重试');
        const path: string = directory + '/' + file.name;


        if (!await this.installed(path, file)) {
          const temporary: string = path + '.part';
          const expected: LocalSpeechFile = file.sha256.length > 0 ? file :
            { name: file.name, size: await this.auxiliarySize(file), sha256: '' };
          const digest: string = await this.downloadWithRetry(expected, temporary, completed, this.profile.sources);


          if (this.cancelled) throw new Error('下载已取消，可稍后重试');
          await this.remove(path + '.verified');
          await this.remove(path);
          await fs.rename(temporary, path);
          const marker: fs.File = await fs.open(path + '.verified', fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
          try {
            await fs.write(marker.fd, file.sha256.length > 0 ? digest : expected.size.toString() + ':' + digest);
            await fs.fsync(marker.fd);
          }
          finally { await fs.close(marker); }
        }
        completed += file.sha256.length > 0 ? file.size : (await fs.stat(path)).size;
        this.publish('downloading', completed);
      }
      this.publish('ready', completed);
    } catch (error) {
      this.publish('error', this.state.received, this.cancelled ? '下载已取消，已下载内容会保留，下次继续下载' :
        (error as Error).message || '模型下载失败，请检查网络后重试');
    } finally { this.rejectDownload = undefined; }
  }

  private async partialSize(path: string, file: LocalSpeechFile): Promise<number> {


    if (!await fs.access(path)) return 0;
    const size: number = (await fs.stat(path)).size;


    if (size <= file.size) return size;
    await fs.unlink(path); return 0;
  }

  // The pinned source provides the size of small text assets before resuming their transfer.
  private async auxiliarySize(file: LocalSpeechFile): Promise<number> {
    for (const base of this.profile.sources) {
      if (this.cancelled) throw new Error('下载已取消');
      try { return await this.sizeAtSource(base + file.name, file.size); } catch {}
    }
    throw new Error('无法确认朗读模型配套文件大小，请检查网络后重试');
  }

  private async sizeAtSource(url: string, maximum: number): Promise<number> {
    const request: http.HttpRequest = http.createHttp();
    this.rejectDownload = () => request.destroy();
    try {
      const response: http.HttpResponse = await request.request(url, {
        method: http.RequestMethod.HEAD, connectTimeout: 15000, readTimeout: 20000,
        header: { 'Accept-Encoding': 'identity' }
      });
      const headers: Record<string, string> = response.header as Record<string, string>;
      const lengthKey: string | undefined = Object.keys(headers).find((key: string) => key.toLowerCase() === 'content-length');
      const size: number = lengthKey === undefined ? 0 : Number(headers[lengthKey]);
      if (response.responseCode !== 200 || !Number.isInteger(size) || size <= 0 || size > maximum) {
        throw new Error('无法确认朗读模型配套文件大小，请重试');
      }
      return size;
    } finally {
      if (!this.cancelled) request.destroy();
      this.rejectDownload = undefined;
    }
  }

  private async downloadWithRetry(file: LocalSpeechFile, path: string, completed: number, sources: string[]): Promise<string> {
    let message: string = '模型下载失败，请检查网络后重试';

    for (let attempt: number = 0; attempt < sources.length * 2; attempt++) {


      if (this.cancelled) throw new Error('下载已取消');
      const offset: number = await this.partialSize(path, file);
      this.publish('downloading', completed + offset);
      try {


        if (offset !== file.size) {
          await this.downloadFile(file, path, completed, sources[attempt % sources.length], offset);
        }


        if (this.cancelled) throw new Error('下载已取消');
        this.publish('verifying', completed + file.size);
        const digest: string = (await hash.hash(path, 'sha256')).toLowerCase();
        const size: number = (await fs.stat(path)).size;
        if (file.sha256.length > 0 ? !validLocalSpeechFile(file, size, digest) :
          size !== file.size || !/^[0-9a-f]{64}$/.test(digest)) {

          await this.remove(path);
          throw new Error('模型文件校验失败');
        }
        return digest;
      } catch (error) {
        message = (error as Error).message;


        if (this.cancelled) throw error as Error;


        if (attempt + 1 < sources.length * 2) {
          await new Promise<void>((resolve) => {
            const timer: number = setTimeout(() => { this.rejectDownload = undefined; resolve(); }, 500 * (attempt + 1));
            this.rejectDownload = () => { clearTimeout(timer); this.rejectDownload = undefined; resolve(); };
          });
        }
      }
    }
    throw new Error(message + '；已保留下载进度，可稍后继续');
  }


  private async downloadFile(file: LocalSpeechFile, path: string, completed: number, base: string, offset: number): Promise<void> {
    const connection: http.HttpRequest = http.createHttp();
    let output: fs.File | undefined = undefined;
    let received: number = offset;
    try {
      output = await fs.open(path, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.APPEND);
      const descriptor: number = output.fd;
      await new Promise<void>((resolve, reject) => {
        let settled: boolean = false;
        let ended: boolean = false;
        let response: number = 0;
        let timer: number = -1;
        let lastProgress: number = 0;
        let range: string = '';
        let initialized: boolean = false;
        let resumed: boolean = false;
        let windowStart: number = Date.now();
        let windowBytes: number = received;
        const speedTimer: number = setInterval(() => {


          if (Date.now() - windowStart >= 20000) {


            if ((received - windowBytes) / ((Date.now() - windowStart) / 1000) < 32768) {
              finish(false, '当前下载源持续低速，正在尝试其他下载源');
            }
            windowStart = Date.now(); windowBytes = received;
          }
        }, 1000);
        const finish = (success: boolean, message: string = ''): void => {


          if (settled) return;
          settled = true; clearTimeout(timer); clearInterval(speedTimer); this.rejectDownload = undefined;


          if (success) resolve(); else reject(new Error(message));
        };
        const timeout = (): void => {
          clearTimeout(timer);
          timer = setTimeout(() => finish(false, '模型下载长时间无进展，请检查网络后重试'), 20000);
        };
        const complete = (): void => {


          if (settled) return;


          if (ended && (response === 200 || response === 206)) {


            if (response === 206 && !resumed) { fs.truncateSync(descriptor, 0); finish(false, '模型续传响应无效'); }
            else finish(received === file.size, '模型下载不完整，正在尝试继续下载');
          }
        };
        this.rejectDownload = () => finish(false, '下载已取消');
        connection.on('headersReceive', (headers: Object) => {


          if (settled) return;
          const values: Record<string, string> = headers as Record<string, string>;
          range = '';
          for (const key of Object.keys(values)) if (key.toLowerCase() === 'content-range') range = values[key];
        });
        connection.on('dataReceive', (buffer: ArrayBuffer) => {


          if (settled) return;


          if (this.cancelled) { finish(false, '下载已取消'); return; }
          try {


            if (!initialized) {


              if (range.length > 0) {
                const match: RegExpMatchArray | null = range.match(/^bytes (\d+)-(\d+)\/(\d+)$/i);


                if (match === null || Number(match[1]) !== offset || Number(match[2]) !== file.size - 1 || Number(match[3]) !== file.size) {
                  finish(false, '模型续传响应无效'); return;
                }
                resumed = true;
              } else if (offset > 0) {

                fs.truncateSync(descriptor, 0); received = 0; windowBytes = 0;
              }
              initialized = true;
            }


            if (received + buffer.byteLength > file.size) { finish(false, '模型文件大小异常，请重新下载'); return; }

            let written: number = 0;
            while (written < buffer.byteLength) {
              const count: number = fs.writeSync(descriptor, buffer.slice(written));


              if (count <= 0) throw new Error('Incomplete write');
              written += count;
            }
            received += buffer.byteLength;
            timeout();


            if (Date.now() - lastProgress >= 200) {
              lastProgress = Date.now(); this.publish('downloading', completed + received);
            }
          } catch { finish(false, '无法保存模型，请检查剩余存储空间后重试'); }
        });
        connection.on('dataEnd', () => { ended = true; complete(); });
        timeout();


        if (this.cancelled) { finish(false, '下载已取消'); return; }
        connection.requestInStream(base + file.name, {
          method: http.RequestMethod.GET, connectTimeout: 15000, readTimeout: 0,
          header: { 'Range': 'bytes=' + offset.toString() + '-', 'Accept-Encoding': 'identity' }
        }).then(code => {


          if (settled) return;
          response = code;


          if (code !== 200 && code !== 206) {

            fs.truncateSync(descriptor, initialized && !resumed ? 0 : offset);
            finish(false, '模型下载服务暂不可用，请稍后重试');
          } else complete();
        }).catch(() => finish(false, '模型下载失败，请检查网络后重试'));
      });
      await fs.fsync(descriptor);
    } finally {
      this.rejectDownload = undefined;
      connection.off('dataReceive'); connection.off('dataEnd');
      connection.off('headersReceive');
      connection.destroy();


      if (output !== undefined) await fs.close(output);
    }
  }
}

export const localSpeechModelStore: LocalSpeechModelStore = new LocalSpeechModelStore();
