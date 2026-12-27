
import picker from '@ohos.file.picker';
import fs from '@ohos.file.fs';
import util from '@ohos.util';
import fileUri from '@ohos.file.fileuri';

const MAX_BYTES = 8192;
const MAX_FILE_BYTES = 8 * 1024 * 1024;
const BINARY_FILE = /\.(png|jpe?g|webp|gif|bmp|pdf|docx?|pptx?)$/i;

export async function pickFile(context) {
  const options = new picker.DocumentSelectOptions();
  options.maxSelectNumber = 1;
  options.fileSuffixFilters = ['附件|.png,.jpg,.jpeg,.webp,.gif,.bmp,.pdf,.doc,.docx,.ppt,.pptx,.txt,.md,.csv,.json,.log'];
  const uris = await new picker.DocumentViewPicker(context).select(options);
  if (uris.length === 0) return null;
  const name = new fileUri.FileUri(uris[0]).name;
  const file = await fs.open(uris[0], fs.OpenMode.READ_ONLY);
  try {
    if (BINARY_FILE.test(name)) {
      const buffer = new ArrayBuffer(64 * 1024);
      const chunks = [];

      let total = 0;
      for (let read = await fs.read(file.fd, buffer); read > 0; read = await fs.read(file.fd, buffer)) {
        total += read;
        if (total > MAX_FILE_BYTES) throw new Error('附件超过 8 MiB，请压缩后重试');
        chunks.push(new Uint8Array(buffer.slice(0, read)));
      }
      const bytes = new Uint8Array(total);
      let offset = 0;
      for (const chunk of chunks) {
        bytes.set(chunk, offset);
        offset += chunk.length;
      }
      return { name, text: '', base64: await new util.Base64Helper().encodeToString(bytes) };
    }
    const buffer = new ArrayBuffer(4096);
    const decoder = util.TextDecoder.create('utf-8', { fatal: true });

    const chunks = [];
    let total = 0;
    for (let read = await fs.read(file.fd, buffer); read > 0; read = await fs.read(file.fd, buffer)) {
      total += read;
      if (total > MAX_BYTES) throw new Error('附件超过 8 KB，请截取所需片段后重试');
      chunks.push(decoder.decodeToString(new Uint8Array(buffer, 0, read), { stream: true }));
    }
    chunks.push(decoder.decodeToString(new Uint8Array(0)));
    return { name, text: chunks.join('') };
  } finally {
    await fs.close(file);
  }
}
