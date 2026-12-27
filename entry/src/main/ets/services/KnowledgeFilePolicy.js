export const MAX_KNOWLEDGE_BYTES = 20 * 1024 * 1024;
export const MAX_KNOWLEDGE_TEXT = 2000000;
export const KNOWLEDGE_SUFFIXES = ['md', 'txt', 'pdf', 'ppt', 'pptx', 'png', 'jpg', 'jpeg', 'webp'];
export function knowledgeFormat(name) {
  const match = String(name).match(/\.([a-z]+)$/i);
  const format = match?.[1].toLowerCase();
  if (!KNOWLEDGE_SUFFIXES.includes(format)) throw new Error('支持 Markdown、TXT、PDF、PPT、PPTX、PNG、JPEG 和 WebP');
  return format;
}
export function validateKnowledgeText(text) {
  if (!text.trim()) throw new Error('没有可用正文');
  if (text.length > MAX_KNOWLEDGE_TEXT) throw new Error('正文超过 200 万字符，请拆分资料后导入');


  if (text.includes('\uFFFD')) throw new Error('文字编码异常，请转换为 UTF-8 后重试');
  return text.replace(/^\uFEFF/, '');
}
