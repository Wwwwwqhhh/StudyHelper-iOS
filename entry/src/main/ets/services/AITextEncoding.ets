

export function decodeAIConfigUtf8(bytes: Uint8Array): string {
  let text: string = '';
  let index: number = 0;
  while (index < bytes.length) {
    const first: number = bytes[index++];
    let code: number = first;
    let extra: number = 0;
    let minimum: number = 0;
    if (first >= 0xC2 && first <= 0xDF) {
      code = first & 0x1F; extra = 1; minimum = 0x80;
    } else if (first >= 0xE0 && first <= 0xEF) {
      code = first & 0x0F; extra = 2; minimum = 0x800;
    } else if (first >= 0xF0 && first <= 0xF4) {
      code = first & 0x07; extra = 3; minimum = 0x10000;
    } else if (first > 0x7F) {
      throw new Error('Invalid UTF-8 configuration');
    }
    if (index + extra > bytes.length) {
      throw new Error('Incomplete UTF-8 configuration');
    }
    for (let offset: number = 0; offset < extra; offset++) {
      const next: number = bytes[index++];
      if ((next & 0xC0) !== 0x80) {
        throw new Error('Invalid UTF-8 continuation');
      }
      code = (code << 6) | (next & 0x3F);
    }
    if (code < minimum || code > 0x10FFFF || (code >= 0xD800 && code <= 0xDFFF)) {
      throw new Error('Invalid UTF-8 codepoint');
    }
    if (text.length === 0 && index === 3 && code === 0xFEFF) {
      continue;
    }
    if (code <= 0xFFFF) {
      text += String.fromCharCode(code);
    } else {
      const pair: number = code - 0x10000;
      text += String.fromCharCode(0xD800 + (pair >> 10), 0xDC00 + (pair & 0x3FF));
    }
  }
  return text;
}
