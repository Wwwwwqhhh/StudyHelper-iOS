export const VOICE_REPLY_LIMIT: number = 60;

export function limitVoiceReply(text: string): string {
  const body: string = text.trim();
  // Count a supplementary Unicode character as one, including emoji.
  const chars: string[] = body.match(/[\uD800-\uDBFF][\uDC00-\uDFFF]|[\s\S]/g) ?? [];
  if (chars.length <= VOICE_REPLY_LIMIT) return body;
  for (let i: number = VOICE_REPLY_LIMIT - 1; i >= 0; i--) {
    if (/[。！？!?]/.test(chars[i])) return chars.slice(0, i + 1).join('');
  }
  return chars.slice(0, VOICE_REPLY_LIMIT - 1).join('').trimEnd() + '…';
}
