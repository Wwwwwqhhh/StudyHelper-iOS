import { CourseImportDraft, CourseImportEnvelope, CourseRawEntry, CourseScheduleEntry,
  CourseSectionRange } from '../models/CourseImportModels';

export function normalizeCourseUrl(value: string): string {

  const trimmed: string = value.trim();
  const url: string = /^[a-z][a-z0-9+.-]*:/i.test(trimmed) ? trimmed : 'https://' + trimmed;


  if (trimmed.length === 0 || trimmed.length > 4096 || /[\s\\]/.test(url) ||
    !/^https?:\/\/[a-z0-9.-]+(?::\d{1,5})?(?:[/?#]|$)/i.test(url) ||
    /^https?:\/\/[^/?#]*@/i.test(url)) {
    throw new Error('请输入有效的 http/https 学校网址，不接受账号或脚本地址');
  }
  const authority: string = url.split('/')[2];
  const port: string = authority.includes(':') ? authority.split(':')[1] : '';


  if (port.length > 0 && (Number(port) < 1 || Number(port) > 65535)) {
    throw new Error('网址端口无效');
  }
  return url;
}

export function courseUrlOrigin(value: string): string {
  const url: string = normalizeCourseUrl(value);
  const parts: RegExpMatchArray | null = url.match(/^(https?):\/\/([^/?#]+)/i);


  if (parts === null) {
    throw new Error('无法识别学校网址来源');
  }
  const scheme: string = parts[1].toLowerCase();
  const hostParts: string[] = parts[2].toLowerCase().split(':');
  const port: number = hostParts.length > 1 ? Number(hostParts[1]) : 0;
  const suffix: string = port === 0 || (scheme === 'http' && port === 80) || (scheme === 'https' && port === 443) ?
    '' : ':' + port.toString();
  return scheme + '://' + hostParts[0] + suffix;
}

export function parseCourseWeeks(value: string): number[] {

  const normalized: string = value.replace(/（/g, '(').replace(/）/g, ')')
    .replace(/[，、；;]/g, ',').replace(/[~～—–至]/g, '-').replace(/\s/g, '');
  const result: number[] = [];


  if (normalized.length === 0 || normalized.length > 500) {
    throw new Error('周次缺失或过长');
  }
  for (const segment of normalized.split(',')) {
    const single: boolean = segment.includes('单');
    const double: boolean = segment.includes('双');


    if (single && double) {
      throw new Error('同一周次片段同时包含单周和双周');
    }
    const clean: string = segment.replace(/第|周|单|双|\(|\)/g, '');


    if (!/^\d{1,2}(-\d{1,2})?$/.test(clean)) {
      throw new Error('无法解释周次');
    }
    const numbers: number[] = clean.split('-').map((part: string): number => Number(part));
    const first: number = numbers[0];
    const last: number = numbers.length === 1 ? first : numbers[1];


    if (first < 1 || last > 60 || first > last) {
      throw new Error('周次范围无效（支持 1—60 周）');
    }
    for (let week: number = first; week <= last; week++) {


      if ((!single || week % 2 === 1) && (!double || week % 2 === 0) && !result.includes(week)) {
        result.push(week);
      }
    }
  }


  if (result.length === 0) {
    throw new Error('周次没有有效上课周');
  }
  return result.sort((left: number, right: number): number => left - right);
}

export function parseCourseSections(value: string): CourseSectionRange[] {
  let clean: string = value.replace(/第|节|\[|\]|【|】|\s/g, '')
    .replace(/[，、；;]/g, ',').replace(/[~～—–至]/g, '-');


  if (/^(\d{2}){2,15}$/.test(clean) && !clean.includes('-')) {

    const pieces: string[] = [];
    for (let index: number = 0; index < clean.length; index += 2) {
      pieces.push(Number(clean.slice(index, index + 2)).toString());
    }
    clean = pieces.join(',');
  }
  const nodes: number[] = [];


  if (clean.length === 0 || clean.length > 200) {
    throw new Error('节次缺失或过长');
  }
  for (const segment of clean.split(',')) {


    if (!/^\d{1,2}(-\d{1,2})?$/.test(segment)) {
      throw new Error('无法解释节次');
    }
    const values: number[] = segment.split('-').map((part: string): number => Number(part));
    const start: number = values[0];
    const end: number = values.length === 1 ? start : values[1];


    if (start < 1 || end > 30 || start > end) {
      throw new Error('节次范围无效（支持 1—30 节）');
    }
    for (let node: number = start; node <= end; node++) {


      if (!nodes.includes(node)) {
        nodes.push(node);
      }
    }
  }
  nodes.sort((left: number, right: number): number => left - right);
  const ranges: CourseSectionRange[] = [];
  for (const node of nodes) {


    if (ranges.length > 0 && ranges[ranges.length - 1].end + 1 === node) {
      ranges[ranges.length - 1].end = node;
    } else {
      ranges.push({ start: node, end: node });
    }
  }
  return ranges;
}

export function unwrapCourseScriptResult(raw: string): string {


  if (raw.length > 2 * 1024 * 1024) {
    throw new Error('课表数据超出读取上限');
  }
  let text: string = raw;
  // Android WebView can JSON-quote the JS string; Harmony returns it directly.


  if (text.startsWith('"')) {
    text = JSON.parse(text) as string;
  }


  if (typeof text !== 'string') {
    throw new Error('网页回传类型无效');
  }
  let bytes: number = 0;
  for (let index: number = 0; index < text.length; index++) {
    const code: number = text.charCodeAt(index);


    if (code < 128) {
      bytes += 1;
    } else if (code < 2048) {
      bytes += 2;
    } else if (code >= 0xD800 && code <= 0xDBFF && index + 1 < text.length &&
      text.charCodeAt(index + 1) >= 0xDC00 && text.charCodeAt(index + 1) <= 0xDFFF) {
      bytes += 4;
      index += 1;
    } else {
      bytes += 3;
    }


    if (bytes > 2 * 1024 * 1024) {
      throw new Error('课表数据超出 2 MiB 读取上限');
    }
  }
  return text;
}

export function parseCourseImport(raw: string, requestId: string, system: string, origin: string,
  allowMissingWeeks: boolean = false): CourseImportDraft {
  const text: string = unwrapCourseScriptResult(raw);
  const data: CourseImportEnvelope = JSON.parse(text) as CourseImportEnvelope;


  if (data === null || typeof data !== 'object' || data.version !== 1 || data.requestId !== requestId ||
    data.system !== system || data.origin !== origin || typeof data.ok !== 'boolean' ||
    !Array.isArray(data.entries) || data.entries.length > 2000 || typeof data.academicTerm !== 'string' ||
    data.academicTerm.length > 200) {
    throw new Error('网页返回了无效或过期的课表数据');
  }


  if (!data.ok) {
    throw new Error('未能读取课表：' + (typeof data.error === 'string' ? data.error.slice(0, 200) : '请进入个人课表后重试'));
  }
  const draft: CourseImportDraft = {
    system: system, origin: origin, academicTerm: data.academicTerm,
    entries: [], errors: [], warnings: [], duplicateCount: 0
  };
  const keys: string[] = [];
  for (let index: number = 0; index < data.entries.length; index++) {


    if (draft.entries.length > 2000) {
      throw new Error('拆分后的上课安排超过 2000 条，未导入');
    }
    const entry: CourseRawEntry = data.entries[index];
    try {


      if (entry === null || typeof entry !== 'object' || typeof entry.title !== 'string' ||
        entry.title.trim().length === 0 || entry.title.length > 200 || typeof entry.teacher !== 'string' ||
        entry.teacher.length > 200 || typeof entry.location !== 'string' || entry.location.length > 300 ||
        typeof entry.weekday !== 'string' || !/^[1-7]$/.test(entry.weekday) ||
        typeof entry.sections !== 'string' || typeof entry.weeks !== 'string' ||
        typeof entry.startTime !== 'string' || typeof entry.endTime !== 'string') {
        throw new Error('课程名称、星期或文字字段无效');
      }
      // An empty value is allowed only in a preview draft, never in persisted schedules.
      // Non-empty but malformed week expressions must still fail rather than be replaced.
      const missingWeeks: boolean = allowMissingWeeks && entry.weeks.trim().length === 0;
      const weeks: number[] = missingWeeks ? [] : parseCourseWeeks(entry.weeks);
      const ranges: CourseSectionRange[] = parseCourseSections(entry.sections);
      for (const range of ranges) {
        const item: CourseScheduleEntry = {
          id: requestId + '-' + index.toString() + '-' + range.start.toString(),
          title: entry.title.trim(), teacher: entry.teacher.trim(), location: entry.location.trim(),
          weekday: Number(entry.weekday), startSection: range.start, endSection: range.end,
          weeks: weeks, weeksText: missingWeeks ? '' : entry.weeks,
          startTime: '', endTime: ''
        };
        // No guessed clock times: imports currently guarantee section numbers only.
        const key: string = JSON.stringify([item.title, item.teacher, item.location, item.weekday,
          item.startSection, item.endSection, item.weeks]);


        if (keys.includes(key)) {
          draft.duplicateCount += 1;
        } else {
          keys.push(key);
          draft.entries.push(item);
        }
      }
    } catch (error) {
      draft.errors.push('第 ' + (index + 1).toString() + ' 条：' + (error as Error).message);
    }
  }


  if (draft.entries.length === 0 && draft.errors.length === 0) {
    draft.errors.push('未读取到课程，请进入个人课表并确认学期后重试');
  }


  if (draft.entries.length > 2000) {
    throw new Error('拆分后的上课安排超过 2000 条，未导入');
  }


  if (draft.entries.some((entry: CourseScheduleEntry): boolean => entry.weeks.length === 0)) {
    draft.warnings.push('有课程未提供周次，请在预览中选择适用起止周；未确认前不能保存。');
  }
  appendCourseOverlapWarnings(draft);
  return draft;
}

function appendCourseOverlapWarnings(draft: CourseImportDraft): void {
  for (let left: number = 0; left < draft.entries.length; left++) {
    const a: CourseScheduleEntry = draft.entries[left];
    for (let right: number = left + 1; right < draft.entries.length; right++) {
      const b: CourseScheduleEntry = draft.entries[right];


      if (a.weekday === b.weekday && a.startSection <= b.endSection && b.startSection <= a.endSection &&
        a.weeks.some((week: number): boolean => b.weeks.includes(week))) {
        const warning: string = a.title + ' 与 ' + b.title + ' 存在重叠安排，未自动删除';


        if (!draft.warnings.includes(warning)) draft.warnings.push(warning);


        if (draft.warnings.length >= 20) {
          return;
        }
      }
    }
  }
}

// Apply a native user choice only to entries whose source supplied no weeks.
// Keep the original draft unchanged so cancelling/back navigation discards the choice.
export function resolveMissingCourseWeeks(draft: CourseImportDraft, first: number, last: number): CourseImportDraft {


  if (!Number.isInteger(first) || !Number.isInteger(last) || first < 1 || last > 60 || first > last ||
    draft.errors.length > 0 || draft.entries.length === 0) throw new Error('请选择有效的适用周次（第 1—60 周）。');
  const expression: string = first.toString() + '-' + last.toString() + '周';
  const weeks: number[] = parseCourseWeeks(expression);
  const result: CourseImportDraft = { system: draft.system, origin: draft.origin, academicTerm: draft.academicTerm,
    entries: [], errors: draft.errors.slice(), warnings: draft.warnings.filter((text: string): boolean =>
      text !== '有课程未提供周次，请在预览中选择适用起止周；未确认前不能保存。'),
    duplicateCount: draft.duplicateCount, evidenceText: draft.evidenceText };
  let resolved: boolean = false;
  for (const entry of draft.entries) {
    const missing: boolean = entry.weeks.length === 0 && entry.weeksText.trim().length === 0;


    if (entry.weeks.length === 0 && !missing) throw new Error('原有周次无效，不能用手选周次覆盖。');
    resolved = resolved || missing;
    result.entries.push({ id: entry.id, title: entry.title, teacher: entry.teacher, location: entry.location,
      weekday: entry.weekday, startSection: entry.startSection, endSection: entry.endSection,
      weeks: missing ? weeks.slice() : entry.weeks.slice(), weeksText: missing ? expression : entry.weeksText,
      startTime: entry.startTime, endTime: entry.endTime });
  }


  if (resolved) result.warnings.push('网页未提供周次的课程已由你指定为第 ' + first.toString() + '—' + last.toString() + ' 周；已有周次保持原文。');
  appendCourseOverlapWarnings(result);
  return result;
}
