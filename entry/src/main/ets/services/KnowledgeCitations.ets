import { KnowledgeHit } from '../models/KnowledgeModels';


export interface KnowledgeCitation {
  messageId: string;
  citationId: string;
  documentId: string;
  revisionId: string;
  chunkId: string;
  courseId: string;
  courseName: string;
  title: string;
  heading: string;
  excerpt: string;
  page?: number;
  index: number;
  deferred?: boolean;
  pending?: boolean;
}

const KNOWLEDGE_MARKER: string = '\n\n【课程资料快照】\n';

function allKnowledgeCitations(text: string): KnowledgeCitation[] {
  const offset: number = text.lastIndexOf(KNOWLEDGE_MARKER);


  if (offset < 0 || text.length - offset > 60000) return [];
  try {
    const items: KnowledgeCitation[] = JSON.parse(text.slice(offset + KNOWLEDGE_MARKER.length)) as KnowledgeCitation[];


    if (!Array.isArray(items) || items.length > 15) return [];
    return items.filter((item: KnowledgeCitation): boolean => item !== null && typeof item === 'object' &&
      /^K[1-9][0-9]*$/.test(item.citationId) && typeof item.documentId === 'string' && typeof item.revisionId === 'string' &&
      typeof item.chunkId === 'string' && typeof item.excerpt === 'string' && item.excerpt.length <= 18000 &&
      typeof item.title === 'string' && typeof item.courseName === 'string' && typeof item.heading === 'string' &&
      typeof item.courseId === 'string' && typeof item.messageId === 'string' && Number.isInteger(item.index) &&
      (item.page === undefined || (Number.isInteger(item.page) && item.page > 0)));
  } catch { return []; }
}

export function knowledgeCitations(text: string): KnowledgeCitation[] {
  return allKnowledgeCitations(text).filter((item: KnowledgeCitation): boolean => item.deferred !== true);
}


export function deferredKnowledgeHits(text: string): KnowledgeHit[] {
  return allKnowledgeCitations(text).filter((item: KnowledgeCitation): boolean => item.deferred === true || item.pending === true).map((item: KnowledgeCitation): KnowledgeHit => ({
    id: item.chunkId, documentId: item.documentId, revisionId: item.revisionId, courseId: item.courseId, courseName: item.courseName,
    title: item.title, heading: item.heading, text: item.excerpt, page: item.page, index: item.index, score: 0
  }));
}

export function knowledgeReplyBody(text: string): string {
  const offset: number = text.indexOf(KNOWLEDGE_MARKER);
  return offset < 0 ? text : text.slice(0, offset);
}

export function resolveKnowledgeCitation(text: string, url: string): KnowledgeCitation | undefined {


  if (!/^knowledge:\/\/K[1-9][0-9]*$/.test(url)) return undefined;
  return knowledgeCitations(text).find((item: KnowledgeCitation): boolean => url === 'knowledge://' + item.citationId);
}

export function examNewQuestionOffset(text: string): number {
  const headings: RegExp = /(^|[\n。！？!?])\s*(?:#{1,6}\s*)?(?:\*\*)?(第[一二三四五六七八九十0-9]+题|练习题|下一题|新题|巩固题|再练一题|请(?:你)?(?:作答|回答|计算|选择))([^\n。！？!?]*)/g;
  let match: RegExpExecArray | null;
  while ((match = headings.exec(text)) !== null) {



    if (/^[\s:：*（(]*(?:反馈|讲解|解析|批改|回顾|正确|答对|答错|你的作答)/.test(match[3])) continue;
    return match.index;
  }
  return -1;
}

export function reviewedKnowledgeReferences(text: string, answer: string): string {
  const boundary: number = examNewQuestionOffset(text);
  const feedback: string = boundary < 0 ? text : text.slice(0,boundary);
  const expected: string = answer.replace(/\[K[1-9][0-9]*\]|\s|\*/g,'');


  if (expected.length < 2) return '';
  const escaped: string = expected.replace(/[.*+?^${}()|[\]\\]/g,'\\$&');
  const sameAnswer: RegExp = new RegExp('(^|[^A-Za-z0-9])' + escaped + '($|[^A-Za-z0-9])');
  const references: string[] = [];
  for (const clause of feedback.split(/[\n。！？!?；;]/)) {


    if (!sameAnswer.test(clause.replace(/\s|\*/g,''))) continue;
    for (const token of clause.match(/\[K[1-9][0-9]*\]/g) || []) if (!references.includes(token)) references.push(token);
  }
  return references.join(' ');
}

export function appendKnowledgeCitations(text: string, hits: KnowledgeHit[], messageId: string, hide: boolean = false, hideAfter: number = -1): string {

  const originalBody: string = knowledgeReplyBody(text);
  const normalizeLink = (_token: string, label: string, url: string): string => {
    const match: RegExpExecArray | null = /^knowledge:\/\/K([1-9][0-9]*)$/.exec(url);
    return match !== null && hits[Number(match[1]) - 1] !== undefined ? '[K' + match[1] + ']' : label;
  };
  let body: string = originalBody.replace(/\[([^\]]*)\]\((knowledge:[^)]*)\)/gi, normalizeLink);
  // The boundary was computed before link normalization; preserve its position
  // when model-authored hyperlinks shrink to controlled citation tokens.
  const boundary: number = hideAfter < 0 ? -1 : originalBody.slice(0,hideAfter).replace(/\[([^\]]*)\]\((knowledge:[^)]*)\)/gi, normalizeLink).length;
  const snapshots: KnowledgeCitation[] = [];
  body = body.replace(/\[K([1-9][0-9]*)\]/g, (token: string, number: string, offset: number): string => {
    const deferred: boolean = hide || (boundary >= 0 && offset >= boundary);
    const position: number = Number(number) - 1;
    const hit: KnowledgeHit | undefined = hits[position];


    if (hit === undefined) return deferred ? '' : token;
    const citationId: string = 'K' + number;
    const existing: KnowledgeCitation | undefined = snapshots.find((item: KnowledgeCitation): boolean => item.citationId === citationId);


    if (existing !== undefined) {



      if (deferred) existing.pending = true;
      else if (existing.deferred === true) { existing.pending = true; existing.deferred = undefined; }
    } else snapshots.push({
      messageId: messageId, citationId: citationId, documentId: hit.documentId, revisionId: hit.revisionId,
      chunkId: hit.id, courseId: hit.courseId, courseName: hit.courseName, title: hit.title, heading: hit.heading,
      excerpt: hit.text, page: hit.page, index: hit.index, deferred: deferred ? true : undefined
    });


    if (deferred) return '';
    return '[' + citationId + '](knowledge://' + citationId + ')';
  });
  return snapshots.length > 0 ? body + KNOWLEDGE_MARKER + JSON.stringify(snapshots) : body;
}
