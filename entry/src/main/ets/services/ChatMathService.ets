
export function hasChatMath(text: string): boolean {
  if (text.length > 60000 || !/[\\$]/.test(text)) return false;
  const prose: string = text.replace(/```[\s\S]*?(?:```|$)|~~~[\s\S]*?(?:~~~|$)|`[^`\r\n]+`/g, '');

  const bracketStart: number = prose.indexOf('\\[');
  const dollarStart: number = prose.indexOf('$$');
  if ((bracketStart >= 0 && prose.lastIndexOf('\\]') > bracketStart + 2) ||
    (dollarStart >= 0 && prose.lastIndexOf('$$') > dollarStart + 2)) return true;
  if (prose.includes('\\(') && prose.includes('\\)') && prose.split(/\r?\n/).some((line: string): boolean => {
    const start: number = line.indexOf('\\(');
    return start >= 0 && line.lastIndexOf('\\)') > start + 2;
  })) return true;
  const candidates: RegExp = /(?:^|[^\\$])\$([^\s$][^$\r\n]*?)\$(?![\d$])/g;
  let match: RegExpExecArray | null = candidates.exec(prose);
  while (match !== null) {
    const value: string = match[1];
    if (value.trimEnd() === value && (!/^\d/.test(value) || !/[a-zA-Z\u3400-\u9fff]/.test(value) ||
      /[\\^_+*=<>/]/.test(value))) return true;
    match = candidates.exec(prose);
  }
  return false;
}

export function hasRichChatText(text: string): boolean {
  return hasChatMath(text) || (text.length <= 60000 &&
    /[*_`~|]|\[[^\]]+\]\(|^\s*(?:#{1,6}\s|>\s?|[-+]\s|\d+[.)]\s|--+\s*$)|\n[=-]+\s*$/m.test(text));
}

export function chatMathRenderScript(text: string, revision: number): string {
  // 模型文本先序列化为 JSON 参数，不能直接拼接为可执行脚本。
  return 'window.studyHelperMath.render(' + JSON.stringify({ id: revision, text: text }) + ');';
}

export function chatMathHeight(message: string, revision: number): number {
  // 高度回报必须属于当前渲染代次，旧页面的迟到回调不能改变新消息的布局。
  const match: RegExpMatchArray | null = message.match(/^StudyHelperMath:(\d+):(\d+)$/);
  if (match === null || Number(match[1]) !== revision) return 0;
  const height: number = Number(match[2]);
  return Number.isFinite(height) && height > 0 ? Math.min(4800, Math.max(32, height)) : 0;
}

export function chatMathViewportHeight(contentHeight: number, physicalLimitVp: number): number {
  const limit: number = Number.isFinite(physicalLimitVp) ? Math.min(480, Math.max(32, physicalLimitVp)) : 480;
  return Math.min(limit, Math.max(32, Number.isFinite(contentHeight) ? contentHeight : 80));
}

export function chatMathPlaceholderHeight(text: string): number {
  const lines: number = text.split('\n').reduce((total: number, line: string): number =>
    total + Math.max(1, Math.ceil(line.length / 24)), 0);
  return Math.min(528, Math.max(80, lines * 23 + 32));
}
