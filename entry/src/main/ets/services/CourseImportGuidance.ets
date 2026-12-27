
export const COURSE_TOOLS_ENABLE_HINT: string = '请到学伴右上角设置 → AI 工具权限，开启“允许学伴调用工具”和“导入课表”，再发送“帮我导入课表”。模型和密钥请在 AI 连接设置中配置。';

export function needsCourseImportGuidance(text: string): boolean {
  const value: string = text.trim();
  if (/不要|别(?:再|帮|给|导|识|读|同|添|获)|暂不|不想|不用|先不|无需|取消/.test(value)) return false;
  if (/怎么实现|如何实现|原理|代码|能.*[吗么？?]|可以.*[吗么？?]|是否|支持.*[吗么？?]/.test(value)) return false;
  return /课表|教务.*课程|课程.*教务/.test(value) && /导入|导课表|识别|读取|同步|添加|获取/.test(value);
}

export function courseImportNotStarted(reason: string): string {
  return '本次未发起导入。' + reason + '\n\n可发送“帮我导入课表”重试，或打开“设置 → AI 连接设置”检查连接，或到“设置 → AI 工具权限”检查导入权限；也可从课表页的导入图标手动导入。';
}
