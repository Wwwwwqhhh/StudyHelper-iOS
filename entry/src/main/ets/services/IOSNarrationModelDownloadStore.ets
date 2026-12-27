import { common } from '@kit.AbilityKit';
import fs from '@ohos.file.fs';
import hash from '@ohos.file.hash';
import http from '@ohos.net.http';
import util from '@ohos.util';
import { LocalSpeechFile } from './LocalSpeechModel';
import { LocalSpeechModelStore, LocalModelDownloadProfile, LocalSpeechDownloadState } from './LocalSpeechModelStore';

// Tiny, immutable companion texts from MeloTTS revision 429313d; never model weights.
const IOS_NARRATION_TOKENS: string = 'XyAwCkFBIDEKRSAyCkVFIDMKRW4gNApOIDUKT08gNgpWIDcKYSA4CmE6IDkKYWEgMTAKYWUgMTEKYWggMTIKYWkgMTMKYW4gMTQKYW5nIDE1CmFvIDE2CmF3IDE3CmF5IDE4CmIgMTkKYnkgMjAKYyAyMQpjaCAyMgpkIDIzCmRoIDI0CmR5IDI1CmUgMjYKZTogMjcKZWggMjgKZWkgMjkKZW4gMzAKZW5nIDMxCmVyIDMyCmV5IDMzCmYgMzQKZyAzNQpneSAzNgpoIDM3CmhoIDM4Cmh5IDM5CmkgNDAKaTAgNDEKaTogNDIKaWEgNDMKaWFuIDQ0CmlhbmcgNDUKaWFvIDQ2CmllIDQ3CmloIDQ4CmluIDQ5CmluZyA1MAppb25nIDUxCmlyIDUyCml1IDUzCml5IDU0CmogNTUKamggNTYKayA1NwpreSA1OApsIDU5Cm0gNjAKbXkgNjEKbiA2MgpuZyA2MwpueSA2NApvIDY1Cm86IDY2Cm9uZyA2NwpvdSA2OApvdyA2OQpveSA3MApwIDcxCnB5IDcyCnEgNzMKciA3NApyeSA3NQpzIDc2CnNoIDc3CnQgNzgKdGggNzkKdHMgODAKdHkgODEKdSA4Mgp1OiA4Mwp1YSA4NAp1YWkgODUKdWFuIDg2CnVhbmcgODcKdWggODgKdWkgODkKdW4gOTAKdW8gOTEKdXcgOTIKdiA5Mwp2YW4gOTQKdmUgOTUKdm4gOTYKdyA5Nwp4IDk4CnkgOTkKeiAxMDAKemggMTAxCnp5IDEwMgohIDEwMwo/IDEwNArigKYgMTA1CiwgMTA2Ci4gMTA3CicgMTA4Ci0gMTA5ClNQIDExMApVTksgMTExCg==';
const IOS_NARRATION_LICENSE: string = 'Q29weXJpZ2h0IChjKSAyMDI0IE15U2hlbGwuYWkKClBlcm1pc3Npb24gaXMgaGVyZWJ5IGdyYW50ZWQsIGZyZWUgb2YgY2hhcmdlLCB0byBhbnkgcGVyc29uIG9idGFpbmluZyBhIGNvcHkKb2YgdGhpcyBzb2Z0d2FyZSBhbmQgYXNzb2NpYXRlZCBkb2N1bWVudGF0aW9uIGZpbGVzICh0aGUgIlNvZnR3YXJlIiksIHRvIGRlYWwKaW4gdGhlIFNvZnR3YXJlIHdpdGhvdXQgcmVzdHJpY3Rpb24sIGluY2x1ZGluZyB3aXRob3V0IGxpbWl0YXRpb24gdGhlIHJpZ2h0cwp0byB1c2UsIGNvcHksIG1vZGlmeSwgbWVyZ2UsIHB1Ymxpc2gsIGRpc3RyaWJ1dGUsIHN1YmxpY2Vuc2UsIGFuZC9vciBzZWxsCmNvcGllcyBvZiB0aGUgU29mdHdhcmUsIGFuZCB0byBwZXJtaXQgcGVyc29ucyB0byB3aG9tIHRoZSBTb2Z0d2FyZSBpcwpmdXJuaXNoZWQgdG8gZG8gc28sIHN1YmplY3QgdG8gdGhlIGZvbGxvd2luZyBjb25kaXRpb25zOgoKVGhlIGFib3ZlIGNvcHlyaWdodCBub3RpY2UgYW5kIHRoaXMgcGVybWlzc2lvbiBub3RpY2Ugc2hhbGwgYmUgaW5jbHVkZWQgaW4gYWxsCmNvcGllcyBvciBzdWJzdGFudGlhbCBwb3J0aW9ucyBvZiB0aGUgU29mdHdhcmUuCgpUSEUgU09GVFdBUkUgSVMgUFJPVklERUQgIkFTIElTIiwgV0lUSE9VVCBXQVJSQU5UWSBPRiBBTlkgS0lORCwgRVhQUkVTUyBPUgpJTVBMSUVELCBJTkNMVURJTkcgQlVUIE5PVCBMSU1JVEVEIFRPIFRIRSBXQVJSQU5USUVTIE9GIE1FUkNIQU5UQUJJTElUWSwKRklUTkVTUyBGT1IgQSBQQVJUSUNVTEFSIFBVUlBPU0UgQU5EIE5PTklORlJJTkdFTUVOVC4gSU4gTk8gRVZFTlQgU0hBTEwgVEhFCkFVVEhPUlMgT1IgQ09QWVJJR0hUIEhPTERFUlMgQkUgTElBQkxFIEZPUiBBTlkgQ0xBSU0sIERBTUFHRVMgT1IgT1RIRVIKTElBQklMSVRZLCBXSEVUSEVSIElOIEFOIEFDVElPTiBPRiBDT05UUkFDVCwgVE9SVCBPUiBPVEhFUldJU0UsIEFSSVNJTkcgRlJPTSwKT1VUIE9GIE9SIElOIENPTk5FQ1RJT04gV0lUSCBUSEUgU09GVFdBUkUgT1IgVEhFIFVTRSBPUiBPVEhFUiBERUFMSU5HUyBJTiBUSEUKU09GVFdBUkUu';

class NarrationStorageError extends Error {}

// This implementation is selected only by the iOS narration profile.
export class IOSNarrationModelDownloadStore extends LocalSpeechModelStore {
  private downloadProfile: LocalModelDownloadProfile;
  private downloadState: LocalSpeechDownloadState = { phase: 'idle', received: 0, error: '' };
  private observers: ((state: LocalSpeechDownloadState) => void)[] = [];
  private task: Promise<void> | undefined;
  private stopped: boolean = false;
  private interrupt: (() => void) | undefined;

  constructor(profile: LocalModelDownloadProfile) { super(profile); this.downloadProfile = profile; }

  observe(listener: (state: LocalSpeechDownloadState) => void): () => void {
    this.observers.push(listener); listener(this.downloadState);
    return () => { this.observers = this.observers.filter(item => item !== listener); };
  }

  private notify(phase: string, received: number, error: string = ''): void {
    this.downloadState = { phase: phase, received: received, error: error };
    this.observers.forEach(listener => listener(this.downloadState));
  }

  private checkCancelled(): void { if (this.stopped) throw new Error('下载已取消'); }

  private async isInstalled(path: string, file: LocalSpeechFile): Promise<boolean> {
    try {
      const size: number = (await fs.stat(path)).size;
      const marker: string = await fs.readText(path + '.verified');
      return file.sha256 ? size === file.size && (marker === file.sha256 || marker === size.toString() + ':' + file.sha256) :
        size > 0 && size <= file.size && new RegExp('^' + size.toString() + ':[0-9a-f]{64}$').test(marker);
    } catch { return false; }
  }

  async ready(context: common.Context): Promise<boolean> {
    for (const file of this.downloadProfile.files) {
      if (!await this.isInstalled(this.directory(context) + '/' + file.name, file)) return false;
    }
    return true;
  }

  async requireReady(context: common.Context): Promise<string> {
    if (!await this.ready(context)) throw new Error(this.downloadProfile.missingMessage);
    return this.directory(context);
  }

  download(context: common.Context): Promise<void> {
    if (this.task !== undefined) return this.task;
    this.stopped = false;
    this.task = this.installNarration(context).finally(() => { this.task = undefined; });
    return this.task;
  }

  cancel(): void { this.stopped = true; this.interrupt?.(); }

  private async removeFile(path: string): Promise<void> {
    if (await fs.access(path)) await fs.unlink(path);
  }

  private async writeText(path: string, text: string): Promise<void> {
    const output: fs.File = await fs.open(path, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
    try {
      if (await fs.write(output.fd, text) !== text.length) throw new Error('Incomplete marker write');
      await fs.fsync(output.fd);
    } finally { await fs.close(output); }
  }

  private async savedTotal(context: common.Context): Promise<number> {
    let total: number = 0;
    for (const file of this.downloadProfile.files) {
      const path: string = this.directory(context) + '/' + file.name;
      if (await this.isInstalled(path, file)) total += (await fs.stat(path)).size;
      else {
        try { const size: number = (await fs.stat(path + '.part')).size; if (size > 0 && size <= file.size) total += size; } catch {}
        break;
      }
    }
    return total;
  }

  private async installNarration(context: common.Context): Promise<void> {
    let completed: number = 0;
    try {
      this.notify('downloading', await this.savedTotal(context));
      const directory: string = this.directory(context);
      if (!await fs.access(directory)) await fs.mkdir(directory);
      for (const file of this.downloadProfile.files) {
        this.checkCancelled();
        const path: string = directory + '/' + file.name;
        if (!await this.isInstalled(path, file)) {
          const size: number = file.sha256 ? file.size : await this.auxiliaryLength(path, file);
          const recovered: string | undefined = await this.recoverPublished(path, file, size);
          const digest: string = recovered ?? await this.transfer(path + '.part', file, size, completed);
          this.checkCancelled();
          // A durable journal makes the file/marker publication gap recoverable.
          const marker: string = file.sha256 ? digest : size.toString() + ':' + digest;
          await this.writeText(path + '.verified.tmp', marker);
          this.checkCancelled();
          if (recovered === undefined) {
            await this.removeFile(path);
            await fs.rename(path + '.part', path);
          }
          await this.removeFile(path + '.verified');
          await fs.rename(path + '.verified.tmp', path + '.verified');
        }
        completed += (await fs.stat(path)).size;
        this.notify('downloading', completed);
      }
      this.checkCancelled();
      this.notify('ready', completed);
    } catch (error) {
      this.notify('error', this.downloadState.received, this.stopped ?
        '下载已取消，已下载内容会保留，下次继续下载' :
        ((error as Error).message || '模型下载失败') + '；已保留下载进度，可稍后继续');
    } finally { this.interrupt = undefined; }
  }

  private async recoverPublished(path: string, file: LocalSpeechFile, size: number): Promise<string | undefined> {
    try {
      if ((await fs.stat(path)).size !== size) return undefined;
      this.notify('verifying', this.downloadState.received);
      const digest: string = (await hash.hash(path, 'sha256')).toLowerCase();
      if (file.sha256 ? digest === file.sha256 : await fs.readText(path + '.verified.tmp') === size.toString() + ':' + digest) return digest;
    } catch {}
    return undefined;
  }

  private async fetch(url: string, options: http.HttpRequestOptions, timeout: number): Promise<http.HttpResponse> {
    this.checkCancelled();
    const request: http.HttpRequest = http.createHttp();
    let timer: number = -1;
    try {
      return await new Promise<http.HttpResponse>((resolve, reject) => {
        let settled: boolean = false;
        const fail = (message: string): void => { if (!settled) { settled = true; reject(new Error(message)); } };
        this.interrupt = () => fail('下载已取消');
        timer = setTimeout(() => fail('模型下载长时间无进展，请检查网络后重试'), timeout);
        request.request(url, options).then(response => {
          if (!settled) { settled = true; resolve(response); }
        }).catch(() => fail('模型下载失败，请检查网络后重试'));
      });
    } finally { clearTimeout(timer); this.interrupt = undefined; request.destroy(); }
  }

  private responseHeader(response: http.HttpResponse, name: string): string {
    const headers: Record<string, string> = response.header as Record<string, string>;
    if (!headers) return '';
    const key: string | undefined = Object.keys(headers).find(item => item.toLowerCase() === name);
    return key === undefined ? '' : headers[key];
  }

  private async auxiliaryLength(path: string, file: LocalSpeechFile): Promise<number> {
    try {
      const saved: number = Number(await fs.readText(path + '.size'));
      if (Number.isInteger(saved) && saved > 0 && saved <= file.size) return saved;
    } catch {}
    for (const source of this.downloadProfile.sources) {
      this.checkCancelled();
      let size: number = 0;
      try {
        const response: http.HttpResponse = await this.fetch(source + file.name, {
          method: http.RequestMethod.HEAD, connectTimeout: 20000, readTimeout: 20000,
          header: { 'Accept-Encoding': 'identity' }
        }, 20000);
        if (response.responseCode === 200) size = Number(this.responseHeader(response, 'content-length'));
      } catch {}
      if (!Number.isInteger(size) || size <= 0 || size > file.size) {
        this.checkCancelled();
        try {
          const response: http.HttpResponse = await this.fetch(source + file.name, {
            method: http.RequestMethod.GET, connectTimeout: 20000, readTimeout: 20000,
            expectDataType: http.HttpDataType.ARRAY_BUFFER, maxLimit: 2 * 1024 * 1024,
            header: { 'Range': 'bytes=0-0', 'Accept-Encoding': 'identity' }
          }, 20000);
          const match: RegExpMatchArray | null = this.responseHeader(response, 'content-range').match(/^bytes 0-0\/(\d+)$/i);
          size = response.responseCode === 206 && match !== null ? Number(match[1]) : 0;
        } catch {}
      }
      if (Number.isInteger(size) && size > 0 && size <= file.size) {
        this.checkCancelled();
        await this.writeText(path + '.size.tmp', size.toString());
        await fs.rename(path + '.size.tmp', path + '.size');
        return size;
      }
    }
    this.checkCancelled();
    throw new Error('无法确认朗读模型配套文件大小，请检查网络后重试');
  }

  private async pause(milliseconds: number): Promise<void> {
    this.checkCancelled();
    await new Promise<void>(resolve => {
      const timer: number = setTimeout(() => { this.interrupt = undefined; resolve(); }, milliseconds);
      this.interrupt = () => { clearTimeout(timer); this.interrupt = undefined; resolve(); };
    });
    this.checkCancelled();
  }

  private bundledAuxiliary(file: LocalSpeechFile, size: number): ArrayBuffer | undefined {
    if (this.downloadProfile.version !== 'melotts-zh-en-int8-429313d') return undefined;
    const encoded: string = file.name === 'tokens.txt' ? IOS_NARRATION_TOKENS : file.name === 'LICENSE' ? IOS_NARRATION_LICENSE : '';
    if (!encoded || !file.sha256) return undefined;
    const bytes: Uint8Array = new util.Base64Helper().decodeSync(encoded);
    if (bytes.byteLength !== size) throw new Error('朗读模型配套文件大小不匹配');
    return bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength);
  }

  private async transfer(path: string, file: LocalSpeechFile, size: number, completed: number): Promise<string> {
    let message: string = '模型下载失败';
    for (let attempt: number = 0; attempt < this.downloadProfile.sources.length * 3; attempt++) {
      this.checkCancelled();
      try {
        let received: number = 0;
        if (await fs.access(path)) received = (await fs.stat(path)).size;
        if (!Number.isInteger(received) || received < 0 || received > size) { await this.removeFile(path); received = 0; }
        this.notify('downloading', completed + received);
        const bundled: ArrayBuffer | undefined = this.bundledAuxiliary(file, size);
        while (received < size) {
          this.checkCancelled();
          const end: number = Math.min(received + 1024 * 1024, size) - 1;
          if (bundled !== undefined) {
            await this.appendChunk(path, bundled.slice(received, end + 1));
            received = end + 1;
            this.notify('downloading', completed + received);
            continue;
          }
          const allowFullAuxiliary: boolean = ['lexicon.txt', 'tokens.txt', 'LICENSE'].includes(file.name) && size <= 8 * 1024 * 1024 && file.sha256.length > 0;
          const response: http.HttpResponse = await this.fetch(this.downloadProfile.sources[attempt % this.downloadProfile.sources.length] + file.name, {
            method: http.RequestMethod.GET, connectTimeout: 60000, readTimeout: 60000,
            expectDataType: http.HttpDataType.ARRAY_BUFFER, maxLimit: allowFullAuxiliary ? size + 1 : 2 * 1024 * 1024,
            header: { 'Range': 'bytes=' + received.toString() + '-' + end.toString(), 'Accept-Encoding': 'identity' }
          }, 60000);
          this.checkCancelled();
          const fullSmall: boolean = received === 0 && end === size - 1 && response.responseCode === 200;
          const expected: string = 'bytes ' + received.toString() + '-' + end.toString() + '/' + size.toString();
          const bytes: ArrayBuffer = response.result as ArrayBuffer;
          if (allowFullAuxiliary && response.responseCode === 200 && bytes instanceof ArrayBuffer && bytes.byteLength === size) {
            // Some mirrors ignore Range. Keep the disk checkpoint and append only its missing suffix.
            while (received < size) {
              this.checkCancelled();
              const next: number = Math.min(received + 1024 * 1024, size);
              await this.appendChunk(path, bytes.slice(received, next));
              received = next;
              this.notify('downloading', completed + received);
            }
            continue;
          }
          if ((!fullSmall && (response.responseCode !== 206 || this.responseHeader(response, 'content-range') !== expected)) ||
            !(bytes instanceof ArrayBuffer) || bytes.byteLength !== end - received + 1) throw new Error('模型分段响应无效');
          await this.appendChunk(path, bytes);
          received += bytes.byteLength;
          this.notify('downloading', completed + received);
        }
        this.checkCancelled();
        this.notify('verifying', completed + size);
        const digest: string = (await hash.hash(path, 'sha256')).toLowerCase();
        if ((await fs.stat(path)).size !== size || !/^[0-9a-f]{64}$/.test(digest) || (file.sha256 && digest !== file.sha256)) {
          await this.removeFile(path); throw new Error('模型文件校验失败');
        }
        return digest;
      } catch (error) {
        this.checkCancelled();
        if (error instanceof NarrationStorageError) throw error;
        message = (error as Error).message;
        if (attempt + 1 < this.downloadProfile.sources.length * 3) await this.pause(Math.min(4000, 500 * Math.pow(2, attempt)));
      }
    }
    throw new Error(message);
  }

  private async appendChunk(path: string, bytes: ArrayBuffer): Promise<void> {
    let output: fs.File | undefined;
    try {
      output = await fs.open(path, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.APPEND);
      let written: number = 0;
      while (written < bytes.byteLength) {
        const count: number = fs.writeSync(output.fd, bytes.slice(written));
        if (!Number.isInteger(count) || count <= 0 || count > bytes.byteLength - written) throw new Error('Incomplete chunk write');
        written += count;
      }
      await fs.fsync(output.fd);
    } catch { throw new NarrationStorageError('无法保存模型，请检查剩余存储空间后重试'); }
    finally { if (output !== undefined) await fs.close(output); }
  }
}
