export const SPEECH_INPUT_LEVEL_COLUMNS: number = 7;
export const SPEECH_INPUT_LEVEL_HISTORY: number = 240;
const WINDOW_SAMPLES: number = 672; // 42 ms at 16 kHz

export function speechPcmRms(buffer: ArrayBuffer): number {
  const samples: Int16Array = new Int16Array(buffer, 0, Math.floor(buffer.byteLength / 2));
  if (samples.length === 0) return 0;
  let energy: number = 0;
  for (let index: number = 0; index < samples.length; index++) {
    energy += samples[index] * samples[index];
  }
  return Math.sqrt(energy / samples.length);
}

// Report brightness steps independently of recognition and turn detection.
export class SpeechInputLevel {
  private report: (level: number) => void;
  private samples: number = 0;
  private energy: number = 0;
  private active: boolean = false;

  constructor(report: (level: number) => void) { this.report = report; }

  // Keep speech boundaries and meter history independent of device packet size.
  accept(buffer: ArrayBuffer, onFrame?: (frame: ArrayBuffer, rms: number) => boolean): void {
    const frameBytes: number = 1280; // 40 ms, mono PCM16
    for (let offset: number = 0; offset < buffer.byteLength; offset += frameBytes) {
      const frame: ArrayBuffer = buffer.byteLength <= frameBytes ? buffer : buffer.slice(offset, offset + frameBytes);
      const rms: number = speechPcmRms(frame);
      this.push(rms, Math.floor(frame.byteLength / 2));
      if (onFrame !== undefined && !onFrame(frame, rms)) break;
    }
  }

  private push(rms: number, samples: number): void {
    if (samples <= 0) return;
    this.samples += samples;
    this.energy += rms * rms * samples;
    if (this.active && this.samples < WINDOW_SAMPLES) return;

    const dbfs: number = 20 * Math.log10(Math.max(1e-5, Math.sqrt(this.energy / this.samples) / 32768));
    const strength: number = Math.max(0, Math.min(1, (dbfs + 52) / 40));
    this.samples = 0;
    this.energy = 0;
    this.active = true;
    this.report(Math.round(strength * SPEECH_INPUT_LEVEL_COLUMNS));
  }

  reset(): void {
    this.samples = 0;
    this.energy = 0;
    if (!this.active) return;
    this.active = false;
    this.report(-1);
  }
}
