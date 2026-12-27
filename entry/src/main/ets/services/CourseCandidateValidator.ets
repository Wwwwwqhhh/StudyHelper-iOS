import { CoursePageSnapshot, CoursePageRegion, CoursePageBlock, CourseAICandidate, CourseCandidateEntry, CourseCandidateResult } from '../models/CourseAgentModels';
import { CourseImportDraft, CourseImportEnvelope, CourseRawEntry } from '../models/CourseImportModels';
import { parseCourseImport, parseCourseSections } from './CourseImportService';

function cleanEvidenceText(text: string): string {
  return text.replace(/\s/g, '').replace(/（/g, '(').replace(/）/g, ')')
    .replace(/[~～—–至]/g, '-').toLowerCase();
}

export function parseCoursePageSnapshot(text: string, requestId: string, origin: string): CoursePageSnapshot {

  let bytes: number = 0;
  for (let i: number = 0; i < text.length; i++) {
    const code: number = text.charCodeAt(i);


    if (code < 128) bytes += 1;
    else if (code < 2048) bytes += 2;
    else if (code >= 0xD800 && code <= 0xDBFF && i + 1 < text.length &&
      text.charCodeAt(i + 1) >= 0xDC00 && text.charCodeAt(i + 1) <= 0xDFFF) { bytes += 4; i += 1; }
    else bytes += 3;
  }


  if (bytes > 262144) {
    throw new Error('网页结构超过本次识别上限，请切换更简洁的完整学期视图后重试。');
  }
  const value: CoursePageSnapshot = JSON.parse(text) as CoursePageSnapshot;


  if (value === null || typeof value !== 'object' || value.version !== 1 ||
    value.requestId !== requestId || value.origin !== origin || !Array.isArray(value.regions) ||
    value.regions.length === 0 || value.regions.length > 12 || !Array.isArray(value.issues) || value.issues.length > 20 ||
    !['complete', 'partial', 'unknown'].includes(value.coverage)) {
    throw new Error('无法取得有效课表区域，请进入完整课表页面后重试。');
  }
  let count: number = 0;
  const ids: string[] = [];
  for (const region of value.regions) {


    if (region === null || typeof region !== 'object' || typeof region.id !== 'string' ||
      typeof region.label !== 'string' || typeof region.kind !== 'string' ||
      !Array.isArray(region.blocks) || region.blocks.length === 0 || ids.includes(region.id)) {
      throw new Error('网页区域结构无效。');
    }
    ids.push(region.id);
    for (const block of region.blocks) {
      count += 1;


      if (count > 1600 || block === null || typeof block !== 'object' ||
        typeof block.id !== 'string' || ids.includes(block.id) || typeof block.text !== 'string' ||
        block.text.length > 4000 || !['course', 'context', 'header', 'cell'].includes(block.kind) ||
        !Number.isInteger(block.row) || block.row < -1 || !Number.isInteger(block.column) || block.column < -1 ||
        !Number.isInteger(block.rowSpan) || block.rowSpan < 1 || block.rowSpan > 100 ||
        !Number.isInteger(block.columnSpan) || block.columnSpan < 1 || block.columnSpan > 30 ||
        !Number.isFinite(block.x) || !Number.isFinite(block.y) ||
        !Number.isFinite(block.width) || block.width < 0 || !Number.isFinite(block.height) || block.height < 0) {
        throw new Error('网页字段无效或超过本次识别上限，未导入。');
      }
      ids.push(block.id);
    }
  }


  if (value.issues.some((issue: string): boolean => typeof issue !== 'string' || issue.length > 300)) {
    throw new Error('网页完整性信息无效。');
  }
  return value;
}

function evidenceBlocks(ids: string[], blocks: CoursePageBlock[]): CoursePageBlock[] {



  if (!Array.isArray(ids) || ids.length === 0 || ids.length > 12 ||
    ids.some((id: string): boolean => typeof id !== 'string' || !blocks.some((block: CoursePageBlock): boolean => block.id === id))) {
    return [];
  }
  return blocks.filter((block: CoursePageBlock): boolean => ids.includes(block.id));
}

function sameCourseRegion(source: CoursePageBlock, title: CoursePageBlock, regions: CoursePageRegion[]): boolean {
  return regions.some((region: CoursePageRegion): boolean =>
    region.blocks.some((block: CoursePageBlock): boolean => block.id === source.id) &&
    region.blocks.some((block: CoursePageBlock): boolean => block.id === title.id));
}

function sameCoursePosition(source: CoursePageBlock, title: CoursePageBlock, regions: CoursePageRegion[]): boolean {

  return source.id === title.id || (sameCourseRegion(source, title, regions) && source.row >= 0 && title.row >= 0 &&
    (source.row === title.row || (source.kind === 'header' && source.row <= title.row && source.column <= title.column &&
      source.column + source.columnSpan > title.column)));
}

function weekdaySupported(day: string, text: string): boolean {
  const names: string[] = ['一', '二', '三', '四', '五', '六', '日'];
  const english: string[] = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];
  const full: string[] = ['monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday'];
  const index: number = Number(day) - 1;


  if (index < 0 || index > 6) return false;
  const clean: string = cleanEvidenceText(text);
  return clean.includes('星期' + names[index]) || clean.includes('周' + names[index]) ||
    (index === 6 && (clean.includes('星期天') || clean.includes('周天'))) ||
    new RegExp('\\b(' + english[index] + '|' + full[index] + ')\\b', 'i').test(text);
}

function normalizedCandidateWeekday(value: string): string {
  const clean: string = value.trim().toLowerCase();


  if (/^[1-7]$/.test(clean)) return clean;
  const chinese: string[] = ['一', '二', '三', '四', '五', '六', '日'];
  const english: string[] = ['monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday'];
  for (let i: number = 0; i < 7; i++) {


    if (clean === '星期' + chinese[i] || clean === '周' + chinese[i] || clean === english[i] || clean === english[i].slice(0, 3)) return (i + 1).toString();
  }


  if (clean === '星期天' || clean === '周天') return '7';
  return '';
}

function sectionsSupported(value: string, text: string): boolean {
  const matches: RegExpMatchArray | null = text.match(/(?:第)?\s*(\d{1,2}(?:\s*[-—–~～至,，、]\s*\d{1,2})*)\s*节/);


  if (matches === null) return false;
  try { return JSON.stringify(parseCourseSections(value)) === JSON.stringify(parseCourseSections(matches[1])); }
  catch { return false; }
}

function hasWeekInformation(text: string): boolean {

  return /\d\s*(?:[-~～至—–,，、]\s*\d+\s*)*(?:[（(]\s*[单双]\s*[）)]\s*)?(?:教学周|周|星期)|周次\s*[:：]?\s*第?\s*\d|单周|双周|奇数周|偶数周/.test(text);
}

function courseWeekSource(source: CoursePageBlock, title: CoursePageBlock, regions: CoursePageRegion[]): boolean {


  if (!sameCoursePosition(source, title, regions)) return false;
  // In a weekday grid, adjacent course cells on the same row are different records.
  // In a record table, separate title/week columns still belong to the same record.
  const region = regions.find((item: CoursePageRegion): boolean => item.blocks.some((block: CoursePageBlock): boolean => block.id === title.id));


  if (region === undefined || source.id === title.id || source.kind === 'header') return true;
  const dayColumn = (cell: CoursePageBlock): boolean => region.blocks.some((header: CoursePageBlock): boolean =>
    header.kind === 'header' && header.row < cell.row && header.column <= cell.column &&
    header.column + header.columnSpan > cell.column && ['1', '2', '3', '4', '5', '6', '7'].some((day: string): boolean => weekdaySupported(day, header.text)));
  return !(dayColumn(source) && dayColumn(title) && source.column !== title.column);
}

function blockHasWeekInformation(block: CoursePageBlock, regions: CoursePageRegion[]): boolean {


  if (hasWeekInformation(block.text)) return true;
  return /^\s*\d/.test(block.text) && regions.some((region: CoursePageRegion): boolean =>
    region.blocks.some((item: CoursePageBlock): boolean => item.id === block.id) &&
    region.blocks.some((header: CoursePageBlock): boolean => header.kind === 'header' && /周次|教学周|上课周/.test(header.text) &&
      header.row < block.row && header.column <= block.column && header.column + header.columnSpan > block.column));
}

// Shared by the AI feedback loop and native preview. This never writes a database.
export function validateCourseCandidate(raw: string, snapshot: CoursePageSnapshot,
  readBlockIds: string[]): CourseCandidateResult {
  const errors: string[] = [];
  try {


    if (raw.length > 250000) {
      throw new Error('模型候选超过上限。');
    }
    const candidate: CourseAICandidate = JSON.parse(raw) as CourseAICandidate;


    if (candidate === null || typeof candidate !== 'object' || typeof candidate.academicTerm !== 'string' ||
      candidate.academicTerm.length > 200 || candidate.coverage !== 'complete' ||
      !Array.isArray(candidate.entries) || candidate.entries.length === 0 || candidate.entries.length > 400 ||
      !Array.isArray(candidate.accountedBlockIds)) {
      return { ok: false, errors: ['候选不具备完整课表结构，或缺少课程与覆盖说明。'] };
    }


    if (snapshot.coverage !== 'complete' || snapshot.issues.length > 0) {
      return { ok: false, errors: ['页面覆盖不足：' + (snapshot.issues.join('；') || '请确认当前为完整学期课表后重新读取')] };
    }
    const blocks: CoursePageBlock[] = [];
    snapshot.regions.forEach((region): void => { blocks.push(...region.blocks); });
    const readable: CoursePageBlock[] = blocks.filter((block: CoursePageBlock): boolean => readBlockIds.includes(block.id));
    const courseBlocks: CoursePageBlock[] = blocks.filter((block: CoursePageBlock): boolean => block.kind === 'course');


    if (courseBlocks.length === 0 || courseBlocks.some((block: CoursePageBlock): boolean =>
      !readBlockIds.includes(block.id) || !candidate.accountedBlockIds.includes(block.id))) {
      errors.push('仍有未读取或未说明处理结果的课程块，不能只保存部分课程。');
    }


    if (candidate.accountedBlockIds.some((id: string): boolean => !readBlockIds.includes(id))) {
      errors.push('课程覆盖引用包含未读取的数据。');
    }
    const entries: CourseRawEntry[] = [];
    const mappedIds: string[] = [];
    for (let index: number = 0; index < candidate.entries.length; index++) {
      const item: CourseCandidateEntry = candidate.entries[index];


      if (item === null || typeof item !== 'object' || typeof item.title !== 'string' ||
        typeof item.weekday !== 'string' || typeof item.sections !== 'string' || typeof item.weeks !== 'string' ||
        typeof item.teacher !== 'string' || typeof item.location !== 'string') {
        errors.push('第 ' + (index + 1).toString() + ' 条课程字段类型无效。');
        continue;
      }
      const titles: CoursePageBlock[] = evidenceBlocks(item.titleEvidence, readable);
      const days: CoursePageBlock[] = evidenceBlocks(item.weekdayEvidence, readable);
      const sections: CoursePageBlock[] = evidenceBlocks(item.sectionsEvidence, readable);
      const weeks: CoursePageBlock[] = evidenceBlocks(item.weeksEvidence, readable);
      const missingWeeks: boolean = item.weeks.trim().length === 0;
      const weekSources: CoursePageBlock[] = blocks.filter((block: CoursePageBlock): boolean =>
        block.kind === 'context' || titles.some((title: CoursePageBlock): boolean => courseWeekSource(block, title, snapshot.regions)));
      const validWeeks: boolean = missingWeeks ? Array.isArray(item.weeksEvidence) && item.weeksEvidence.length === 0 &&
        !weekSources.some((block: CoursePageBlock): boolean => blockHasWeekInformation(block, snapshot.regions)) :
        weeks.some((block: CoursePageBlock): boolean => cleanEvidenceText(block.text).includes(cleanEvidenceText(item.weeks)) &&
          (block.kind === 'context' || titles.some((title: CoursePageBlock): boolean => sameCoursePosition(block, title, snapshot.regions))));


      if (titles.length === 0 || days.length === 0 || sections.length === 0 || !validWeeks ||
        !titles.some((block: CoursePageBlock): boolean => cleanEvidenceText(block.text).includes(cleanEvidenceText(item.title))) ||
        (!missingWeeks && weeks.length === 0)) {
        errors.push('第 ' + (index + 1).toString() + ' 条缺少有效字段证据，禁止补造或忽略已有周次；原文确无周次时应留空并等待用户选择。');
        continue;
      }
      const weekday: string = normalizedCandidateWeekday(item.weekday);


      if (!days.some((block: CoursePageBlock): boolean => weekdaySupported(weekday, block.text) &&
        titles.some((title: CoursePageBlock): boolean => sameCoursePosition(block, title, snapshot.regions)))) {
        errors.push('第 ' + (index + 1).toString() + ' 条星期与引用的表头/课程位置不符。');
      }


      if (!sections.some((block: CoursePageBlock): boolean => sectionsSupported(item.sections, block.text) &&
        titles.some((title: CoursePageBlock): boolean => sameCoursePosition(block, title, snapshot.regions)))) {
        // A merged course cell can cover several explicit section rows.
        const sectionText: string = sections.filter((block: CoursePageBlock): boolean =>
          titles.some((title: CoursePageBlock): boolean => sameCourseRegion(block, title, snapshot.regions) &&
            (block.kind === 'header' || block.id === title.id) && block.row >= title.row && block.row < title.row + title.rowSpan))
          .map((block: CoursePageBlock): string => {
            const match: RegExpMatchArray | null = block.text.match(/(?:第)?\s*(\d{1,2}(?:\s*[-—–~～至,，、]\s*\d{1,2})*)\s*节/);
            return match === null ? '' : match[1];
          }).filter((text: string): boolean => text.length > 0).join(',');
        try {


          if (JSON.stringify(parseCourseSections(item.sections)) !== JSON.stringify(parseCourseSections(sectionText))) {
            errors.push('第 ' + (index + 1).toString() + ' 条节次与原文不符。');
          }
        } catch { errors.push('第 ' + (index + 1).toString() + ' 条没有可靠的节次证据。'); }
      }
      for (const value of [item.teacher, item.location]) {


        if (value.length === 0) continue;
        const sources: CoursePageBlock[] = readable.filter((block: CoursePageBlock): boolean =>
          cleanEvidenceText(block.text).includes(cleanEvidenceText(value)) &&
          titles.some((title: CoursePageBlock): boolean => sameCoursePosition(block, title, snapshot.regions)));


        if (sources.length === 0) errors.push('第 ' + (index + 1).toString() + ' 条教师或教室不在原文，缺失时应留空。');
        sources.forEach((block: CoursePageBlock): void => { mappedIds.push(block.id); });
      }
      [item.titleEvidence, item.weekdayEvidence, item.sectionsEvidence, item.weeksEvidence]
        .forEach((ids: string[]): void => { mappedIds.push(...ids); });
      entries.push({ title: item.title, teacher: item.teacher, location: item.location,
        weekday: weekday, sections: item.sections, weeks: item.weeks, startTime: '', endTime: '' });
    }


    if (courseBlocks.some((block: CoursePageBlock): boolean => !mappedIds.includes(block.id))) {
      errors.push('有课程块未映射到任何候选课程，请补读或说明页面不完整。');
    }


    if (errors.length > 0) return { ok: false, errors: errors.slice(0, 12) };
    const envelope: CourseImportEnvelope = { version: 1, requestId: snapshot.requestId,
      system: 'ai_generic', origin: snapshot.origin, ok: true, error: '',
      academicTerm: candidate.academicTerm, entries: entries };
    const draft: CourseImportDraft = parseCourseImport(JSON.stringify(envelope), snapshot.requestId, 'ai_generic', snapshot.origin, true);
    errors.push(...draft.errors);


    if (errors.length > 0) {
      return { ok: false, errors: errors.slice(0, 12) };
    }
    draft.warnings.push('AI 通用识别：请逐项核对课程与原文；上课时间按本机时间表显示。');
    return { ok: true, errors: [], draft: draft };
  } catch {
    return { ok: false, errors: ['候选不具备可保存的完整课表结构，或字段/证据不足。请读取完整信息，不能猜测修补。'] };
  }
}
