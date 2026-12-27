
// Published streaming Paraformer ONNX conversion, pinned to its source revision.
// Weights are downloaded to private storage; no model is shipped in rawfile/assets.
export interface LocalSpeechFile {
  name: string;
  size: number;
  sha256: string;
}

export const LOCAL_SPEECH_VERSION: string = 'paraformer-streaming-int8-8e40c43-v1';
export const LOCAL_SPEECH_BASE: string =
  'https://huggingface.co/csukuangfj/sherpa-onnx-streaming-paraformer-bilingual-zh-en/resolve/8e40c43/';

export const LOCAL_SPEECH_SOURCES: string[] = [
  'https://hf-mirror.com/csukuangfj/sherpa-onnx-streaming-paraformer-bilingual-zh-en/resolve/8e40c43/',
  LOCAL_SPEECH_BASE
];
export const LOCAL_SPEECH_FILES: LocalSpeechFile[] = [
  { name: 'encoder.int8.onnx', size: 165462184, sha256: '81a70226a8934e6ed92aa1d4fc486b428b5398e2f2619ed4897b7294cab90e9a' },
  { name: 'decoder.int8.onnx', size: 71664561, sha256: 'f3cca9f77bb9d93c8fcbfb63ae617b6b1ee96818df3aa3b151c40658fe38594f' },
  { name: 'tokens.txt', size: 75756, sha256: '59aba8873a2ed1e122c25fee421e25f283b63290efbde85c1f01a853d83cb6e6' }
];
export const LOCAL_SPEECH_BYTES: number = 237202501;

export function validLocalSpeechFile(file: LocalSpeechFile, size: number, digest: string): boolean {
  return file.size === size && file.sha256 === digest.toLowerCase();
}
