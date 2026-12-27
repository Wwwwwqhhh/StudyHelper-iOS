
import localSpeech from 'libstudyhelper_speech.so';

export const localBackend = {
  prepare(directory) { return localSpeech.prepare(directory); },
  release() { return localSpeech.release(''); },
  open(directory) { return localSpeech.open(directory); },
  accept(handle, bytes, final) { return localSpeech.accept(handle, bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength), final); },
  close(handle) { return localSpeech.close(handle); }
};


export function synthesizeLocalNarration(directory, text, path, speed) {
  return localSpeech.synthesize(directory, text, path, speed);
}
