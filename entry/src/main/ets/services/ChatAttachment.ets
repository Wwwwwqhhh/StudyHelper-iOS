import { AIModelProfile } from '../models/AIConfigModels';

export interface ChatAttachment {
  name: string;
  text: string;
  mime?: string;
  base64?: string;
}

const ATTACHMENT_LINE: string = '【附件】';
const ATTACHMENT_BODY: string = '\n\n── 文件正文 ──\n';

export function chatAttachmentMessage(question: string, attachment: ChatAttachment): string {

  return ATTACHMENT_LINE + attachment.name + '\n' +
    (question.trim() || (attachment.mime?.startsWith('image/') ? '请帮我看看这张图片。' : '请帮我阅读并概括这个文件。')) +
    (attachment.base64 === undefined ? ATTACHMENT_BODY + attachment.text : '');
}

export function chatAttachmentPreview(message: string): string {
  if (!message.startsWith(ATTACHMENT_LINE)) return message;
  const boundary: number = message.indexOf(ATTACHMENT_BODY);
  return boundary < 0 ? message : message.slice(0, boundary);
}

export function chatAttachmentName(message: string): string {
  if (!message.startsWith(ATTACHMENT_LINE)) return '';
  const end: number = message.indexOf('\n');
  return end < 0 ? '' : message.slice(ATTACHMENT_LINE.length, end);
}

export function chatAttachmentQuestion(message: string): string {
  return chatAttachmentPreview(message).slice(message.indexOf('\n') + 1);
}

export function chatAttachmentType(name: string): string {
  const suffix: string = name.slice(name.lastIndexOf('.') + 1).toLowerCase();
  if (/^(png|jpe?g|webp|gif|bmp)$/.test(suffix)) return '图片';
  if (/^docx?$/.test(suffix)) return 'Word';
  if (/^pptx?$/.test(suffix)) return 'PPT';
  return suffix.toUpperCase();
}

export function imageInputRejection(profile: AIModelProfile): string {

  const model: string = profile.model.trim().toLowerCase();
  if (profile.supportsImageInput === true) return '';
  if (profile.supportsImageInput === false || /(?:^|\/)(deepseek-chat|deepseek-reasoner|deepseek-v4-pro|glm-5\.2)$/.test(model)) {
    return '当前模型不支持图片输入。请换用支持视觉的模型，或移除图片后发送。';
  }
  if (/^qwen(?:4-max|3\.8-(?:max|flash|27b|2\.4t-a95b)|3\.[567]-(?:plus|flash)|2\.5-vl-(?:plus|32b-instruct|72b-instruct)|-vl-(?:plus|max|ocr))(?:-\d{4}(?:-\d\d-\d\d)?|-latest)?$/.test(model) ||
    /^gpt-(?:4o(?:-mini)?|4\.1(?:-mini|-nano)?|5(?:\.[1-6])?(?:-mini|-nano|-pro)?)(?:-\d{4}-\d\d-\d\d)?$/.test(model)) {
    return '';
  }
  return '当前模型的图片能力未确认。请换用支持视觉的模型，或移除图片后发送。';
}

export function validateChatAttachment(name: string, text: string, base64?: string): ChatAttachment {

  const suffixIndex: number = name.lastIndexOf('.');
  const title: string = name.slice(0, suffixIndex).replace(/[\r\n\u0000-\u001f]/g, ' ').trim().slice(0, 80);
  const safeName: string = (title || '附件') + name.slice(suffixIndex);
  if (base64 !== undefined) {
    const types: Record<string, string> = {
      '.png': 'image/png', '.jpg': 'image/jpeg', '.jpeg': 'image/jpeg',
      '.webp': 'image/webp', '.gif': 'image/gif', '.bmp': 'image/bmp',
      '.pdf': 'application/pdf', '.doc': 'application/msword', '.ppt': 'application/vnd.ms-powerpoint',
      '.docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      '.pptx': 'application/vnd.openxmlformats-officedocument.presentationml.presentation'
    };
    const mime: string | undefined = types[name.slice(suffixIndex).toLowerCase()];
    if (mime === undefined) throw new Error('请选择支持的图片、PDF、Word 或 PowerPoint 文件');
    if (base64.length === 0) throw new Error('附件内容为空');
    return { name: safeName, text: '', mime: mime, base64: base64 };
  }
  if (!/\.(txt|md|csv|json|log)$/i.test(name)) {
    throw new Error('请选择 TXT、Markdown、CSV、JSON 或 LOG 文本文件');
  }
  if (text.includes('\u0000') || text.trim().length === 0) {
    throw new Error('附件没有可读取的 UTF-8 文本');
  }
  if (text.length > 1500) {
    throw new Error('附件正文最多 1500 字符，请截取所需片段后重试');
  }
  return { name: safeName, text: text };
}

export function isOfficeAttachment(attachment: ChatAttachment): boolean {
  return attachment.base64 !== undefined && /\.(docx?|pptx?)$/i.test(attachment.name);
}

export function supportsOfficeAttachments(baseUrl: string): boolean {
  return /^https:\/\/(?:maas\.qianwenaiapi\.com|dashscope\.aliyuncs\.com|[a-z0-9-]+\.cn-beijing\.maas\.aliyuncs\.com)\/compatible-mode\/v1$/i.test(baseUrl);
}
