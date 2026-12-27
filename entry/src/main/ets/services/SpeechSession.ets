import { SpeechCapture, SpeechCloudConfig, SpeechDependencies, SpeechEvent, SpeechSystemSession, SpeechViewState } from '../models/SpeechModels';
import { SPEECH_MAX_PCM_BYTES, speechWav } from './SpeechProtocol';
import { SpeechInputLevel } from './SpeechInputLevel';


export class SpeechSession {
  private dependencies: SpeechDependencies;
  private listener: (state: SpeechViewState) => void;
  private inputLevel: SpeechInputLevel;
  private state: SpeechViewState = { phase: 'idle', text: '', error: '', seconds: 0 };
  private generation: number = 0;

  private capture: SpeechCapture | undefined = undefined;
  private system: SpeechSystemSession | undefined = undefined;
  private mode: string = '';
  private autoStop: boolean = true;
  private hotwords: string[] = [];
  private committed: string = '';
  private restarting: boolean = false;
  private systemRequest: number = 0;
  private chunks: ArrayBuffer[] = [];
  private bytes: number = 0;
  private pending: Uint8Array = new Uint8Array(0);
  private frameTimer: number = -1;
  private limitTimer: number = -1;
  private clockTimer: number = -1;
  private waitTimer: number = -1;
  private config: SpeechCloudConfig = { url: '', model: '', credentialId: '' };
  private key: string = '';
  private cleanupTask: Promise<void> = Promise.resolve();

  constructor(dependencies: SpeechDependencies, listener: (state: SpeechViewState) => void,
    onInputLevel: (level: number) => void = () => {}) {
    this.dependencies = dependencies; this.listener = listener;
    this.inputLevel = new SpeechInputLevel(onInputLevel);
  }

  busy(): boolean { return ['permission', 'starting', 'listening', 'recognizing'].includes(this.state.phase); }

  private publish(phase: string, text: string = this.state.text, error: string = ''): void {
    this.state = { phase: phase, text: text, error: error, seconds: this.state.seconds };
    this.listener({ phase: phase, text: text, error: error, seconds: this.state.seconds });
  }

  async start(mode: string, config: SpeechCloudConfig, key: string, autoStop: boolean = true,
    hotwords: string[] = []): Promise<void> {


    if (this.busy()) return;


    if (mode !== 'system' && mode !== 'cloud') { this.publish('error', '', '请选择本地或云端识别'); return; }


    if (mode === 'cloud' && (config.url.length === 0 || config.model.length === 0 || key.length === 0)) {
      this.publish('error', '', config.url.length > 0 && key.length > 0 ?
        '请在右上角的语音识别设置中填写服务商的语音转写模型' :
        '请在右上角的语音识别设置中保存云端转写地址、模型和密钥');
      return;
    }
    const token: number = ++this.generation;

    this.mode = mode; this.autoStop = autoStop;
    this.hotwords = mode === 'system' ? hotwords.slice() : [];
    this.config = { url: config.url, model: config.model, credentialId: config.credentialId }; this.key = key;
    this.state.seconds = 0; this.publish('permission', '');
    try {
      await this.cleanupTask;


      if (token !== this.generation) return;
      const allowed: boolean = await this.dependencies.permission();


      if (token !== this.generation) return;


      if (!allowed) throw new Error('未获得麦克风权限，请在系统设置中允许后重试');
      this.publish('starting');
      this.waitTimer = setTimeout(() => { this.fail(token, '语音服务启动超时，请重试或选择另一种识别方式'); }, 15000);


      if (mode === 'system') {
        const system: SpeechSystemSession = await this.startSystem(token);
        if (token !== this.generation || !system.requiresPcm) return;
        this.frameTimer = setInterval(() => this.frame(), 20);
      }
      const capture: SpeechCapture = this.dependencies.capture();
      this.capture = capture;
      await capture.start((buffer: ArrayBuffer) => this.audio(token, buffer),
        (message: string): void => { this.fail(token, message); });


      if (token === this.generation) this.listening(token);
    } catch (error) { this.fail(token, (error as Error).message || '语音识别不可用，请重新选择识别方式'); }
  }

  private async startSystem(token: number): Promise<SpeechSystemSession> {
    const request: number = ++this.systemRequest;
    const system: SpeechSystemSession = await this.dependencies.system();


    if (token !== this.generation) { system.cancel(); return system; }
    this.system = system;
    await system.start('speech-' + token.toString() + '-' + request.toString() + '-' + Date.now().toString(),
      (event: SpeechEvent) => {


        if (request === this.systemRequest) this.event(token, event);
      }, this.autoStop, this.hotwords);
    return system;
  }

  private async resumeSystem(token: number): Promise<void> {
    this.restarting = true;
    const previous: SpeechSystemSession | undefined = this.system;
    this.system = undefined;
    previous?.cancel();
    this.waitTimer = setTimeout(() => this.fail(token, '本地语音服务重新启动超时，请重试'), 10000);
    try { await this.startSystem(token); }
    catch { this.fail(token, '本地语音服务未能继续录音，请重试'); }
  }

  private listening(token: number): void {


    if (token !== this.generation || this.state.phase === 'listening') return;
    clearTimeout(this.waitTimer);
    this.publish('listening');
    this.clockTimer = setInterval(() => {


      if (token === this.generation && this.state.phase === 'listening') { this.state.seconds += 1; this.publish('listening'); }
    }, 1000);
    this.limitTimer = setTimeout(() => { if (token === this.generation) this.finish(); }, 30000);
  }

  private audio(token: number, buffer: ArrayBuffer, draining: boolean = false): void {


    if (token !== this.generation || (!['starting', 'listening'].includes(this.state.phase) &&
      !(draining && this.state.phase === 'recognizing'))) return;
    const remaining: number = SPEECH_MAX_PCM_BYTES - this.bytes;
    const data: ArrayBuffer = buffer.slice(0, Math.min(buffer.byteLength, remaining));
    this.bytes += data.byteLength;
    if (!draining && data.byteLength >= 2) this.inputLevel.accept(data);


    if (this.mode === 'cloud') this.chunks.push(data);
    else {


      if (this.pending.length + data.byteLength > 64000) {


        this.fail(token, '本地识别处理不及时，请缩短录音后重试');
        return;
      }
      const merged: Uint8Array = new Uint8Array(this.pending.length + data.byteLength);
      merged.set(this.pending); merged.set(new Uint8Array(data), this.pending.length); this.pending = merged;
    }


    if (this.bytes >= SPEECH_MAX_PCM_BYTES) this.finish();
  }

  private frame(): void {



    if (this.system === undefined || this.pending.length < 640) return;
    const bytes: Uint8Array = this.pending.slice(0, 640); this.pending = this.pending.slice(640);
    try { this.system.write(bytes); } catch {


      this.fail(this.generation, '本地语音识别写入失败，请重新录音');
    }
  }

  async finish(): Promise<void> {


    if (this.state.phase !== 'listening') return;
    const token: number = this.generation;
    clearTimeout(this.limitTimer); clearInterval(this.clockTimer); clearInterval(this.frameTimer);
    this.inputLevel.reset();
    this.publish('recognizing');


    if (this.restarting) { this.complete(token, this.committed); return; }
    try {
      const capture: SpeechCapture | undefined = this.capture; this.capture = undefined;


      if (capture !== undefined) {
        const stopping: Promise<void> = capture.stop((buffer: ArrayBuffer): void => { this.audio(token, buffer, true); });
        this.cleanupTask = stopping.catch(() => {});




        if (this.mode !== 'cloud' || capture.drainsOnStop === true) await stopping;
      }


      if (token !== this.generation) return;


      if (this.mode === 'cloud') {
        const wav: ArrayBuffer = speechWav(this.chunks); this.chunks = [];
        const text: string = await this.dependencies.cloud.transcribe(this.config, this.key, wav);


        if (token === this.generation) this.complete(token, text);
      } else {
        while (this.pending.length >= 640 && token === this.generation) {
          this.frame(); await new Promise<void>((resolve: () => void) => { setTimeout(resolve, 20); });
        }


        if (token !== this.generation) return;


        if (this.pending.length > 0) {

          const padded: Uint8Array = new Uint8Array(640); padded.set(this.pending); this.system?.write(padded); this.pending = new Uint8Array(0);
        }
        this.waitTimer = setTimeout(() => this.fail(token, '本地识别未返回结果，请重新录音'), 10000);
        await this.system?.finish();
      }
    } catch (error) { this.fail(token, (error as Error).message || '语音识别失败，请重新录音'); }
  }

  private event(token: number, event: SpeechEvent): void {


    if (token !== this.generation) return;


    if (event.state === 'listening' && !this.system?.requiresPcm) {
      this.restarting = false;
      clearTimeout(this.waitTimer);
      this.listening(token);
    }
    else if (event.state === 'recognizing' && !this.system?.requiresPcm) {


      if (!this.autoStop && this.state.phase === 'listening') return;
      clearTimeout(this.waitTimer);
      clearTimeout(this.limitTimer); clearInterval(this.clockTimer); this.publish('recognizing');
      this.waitTimer = setTimeout(() => this.fail(token, '本地识别未返回结果，请重新录音'), 10000);
    }
    else if (event.state === 'partial') this.publish(this.state.phase, this.withCommitted(event.text).slice(0, 4000));
    else if (event.state === 'result' || event.state === 'silence') {
      const text: string = event.state === 'result' ? this.withCommitted(event.text) : this.committed;


      if (!this.autoStop && !this.system?.requiresPcm && this.state.phase === 'listening') {


        if (text.length > 4000) { this.fail(token, '识别文字超过 4000 字，请缩短录音'); return; }
        this.committed = text;
        this.publish('listening', text);
        this.resumeSystem(token);
      } else if (text.length > 0 || event.state === 'result') this.complete(token, text);
      else this.fail(token, event.text);
    }
    else if (event.state === 'error') this.fail(token, event.text);
  }

  private withCommitted(text: string): string {
    const clean: string = text.trim();
    return this.committed.length > 0 && clean.length > 0 ? this.committed + ' ' + clean : this.committed + clean;
  }

  private complete(token: number, text: string): void {


    if (token !== this.generation) return;


    if (text.trim().length === 0) { this.fail(token, '未识别到文字，请重新录音'); return; }


    if (text.length > 4000) { this.fail(token, '识别文字超过 4000 字，请缩短录音'); return; }
    this.cleanup(); this.publish('done', text.trim());
  }

  private fail(token: number, message: string): void {


    if (token !== this.generation) return;
    this.cleanup(); this.publish('error', this.state.text, message);
  }

  cancel(): void { this.cleanup(); this.publish('idle', ''); }

  private cleanup(): void {

    this.generation += 1;
    this.inputLevel.reset();
    clearTimeout(this.limitTimer); clearTimeout(this.waitTimer); clearInterval(this.clockTimer); clearInterval(this.frameTimer);
    const capture: SpeechCapture | undefined = this.capture; this.capture = undefined;


    if (capture !== undefined) this.cleanupTask = capture.stop().catch(() => {});
    const system: SpeechSystemSession | undefined = this.system; this.system = undefined;


    if (system !== undefined) { try { system.cancel(); } catch {} }
    try { this.dependencies.cloud.cancel(); } catch {}
    this.chunks = []; this.bytes = 0; this.pending = new Uint8Array(0); this.key = '';
    this.committed = ''; this.restarting = false; this.hotwords = [];
  }
}
