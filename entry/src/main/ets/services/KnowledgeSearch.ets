import { KnowledgePage, KnowledgeChunk, KnowledgeHit } from '../models/KnowledgeModels';

// Split at headings/paragraphs; keep display math, tables and worked examples together.
// An indivisible long paragraph is retained rather than silently truncating its conditions.
export function splitKnowledgeDocument(text: string, pages: KnowledgePage[] = []): KnowledgeChunk[] {
  const result: KnowledgeChunk[] = [];
  const sections: KnowledgePage[] = pages.length > 0 ? pages : [{ page: 0, text: text }];
  let heading: string = '';
  let example: boolean = false;
  for (const section of sections) {
    let buffer: string = '';
    let math: boolean = false;
    let fence: boolean = false;
    const flush = (resetExample: boolean = true): void => {


      if (buffer.trim()) result.push({ heading: heading, text: buffer.trim(), page: section.page > 0 ? section.page : undefined, index: result.length });
      buffer = '';


      if (resetExample) example = false;
    };
    for (const line of section.text.replace(/\r\n/g, '\n').split('\n')) {


      if (/^\s*```/.test(line)) fence = !fence;


      if ((line.match(/\$\$/g) || []).length % 2 === 1) math = !math;


      if (!math && !fence && /^#{1,6}\s+/.test(line)) {
        const nextHeading: string = line.replace(/^#+\s+/, '').trim();


        if (!(example && /^(解答|答案|解析|证明|Solution|Answer)/i.test(nextHeading))) {
          flush(); heading = nextHeading;
        }
      }


      if (/(例题|题目|已知[：:]|条件[：:]|Worked example|Given:)/i.test(line)) example = true;


      if (!math && !fence && !example && line.trim() === '' && buffer.length > 1400) flush();
      buffer += line + '\n';
    }
    // Keep page provenance separate, but carry an unfinished example into an answer page.
    flush(false);
  }
  return result;
}

function normalizedKnowledgeText(text: string): string {
  return text.toLowerCase().replace(/不可分割性/g, '原子性').replace(/传输控制协议/g, 'tcp')
    .replace(/结构化查询语言/g, 'sql').replace(/主存储器|主存/g, '内存').replace(/几率/g, '概率')
    .replace(/梯度下降法/g, '梯度下降');
}
function knowledgeTerms(text: string): string[] {
  // Strip only question framing at the boundaries, rather than reducing the matching threshold.
  // Topic words inside a compound question remain mandatory evidence for majority coverage.
  const framed: string = normalizedKnowledgeText(text).trim().replace(/[？?。！!]+$/g, '')
    .replace(/^(请问|请|能否|能不能|可以)?(解释一下|解释|说明一下|说明|介绍一下|介绍|如何理解|怎么理解|如何|怎么|什么是|为什么)\s*/g, '')
    .replace(/(应该怎么理解|应该如何理解|怎么理解|如何理解|是什么意思|是什么|有什么作用|有何作用|有什么意义|的含义|的作用|的意义)\s*$/g, '');
  let topics: string = framed.replace(/\band\b/gi, ' ');
  // Conjunctions delimit topics; their cross-boundary bigrams carry no subject evidence.

  let previousTopics: string = '';
  while (topics !== previousTopics) {
    previousTopics = topics;
    topics = topics.replace(/([\u3400-\u9fff]{2,}?)[和与及](?=[\u3400-\u9fff]{2,})/g, '$1 ');
  }
  const clean: string = topics.replace(/请问|请解释|解释一下|什么是|为什么|如何|怎么|一下|的|了|吗|呢/g, ' ');
  const words: string[] = clean.match(/[a-z][a-z0-9_+.-]*|[\u3400-\u9fff]+/g) || [];
  const terms: string[] = [];
  for (const word of words) {


    if (/^[a-z]/.test(word)) { if (word.length > 1) terms.push(word); }
    else if (word.length >= 2) {
      for (let i: number = 0; i < word.length - 1; i++) terms.push(word.slice(i, i + 2));
    }
  }
  return terms.filter((value: string, index: number) => terms.indexOf(value) === index);
}

function scoredKnowledgeHit(hit: KnowledgeHit, score: number): KnowledgeHit {
  return { id: hit.id, documentId: hit.documentId, revisionId: hit.revisionId, courseId: hit.courseId,
    courseName: hit.courseName, title: hit.title, heading: hit.heading, text: hit.text,
    page: hit.page, index: hit.index, score: score };
}

export class KnowledgeSearchService {
  search(query: string, candidates: KnowledgeHit[], limit: number = 5): KnowledgeHit[] {
    const terms: string[] = knowledgeTerms(query);


    if (terms.length === 0 || !Number.isFinite(limit) || limit <= 0) return [];
    const hits: KnowledgeHit[] = [];
    for (const candidate of candidates) {
      const body: string = normalizedKnowledgeText(candidate.text);
      const heading: string = normalizedKnowledgeText(candidate.heading + ' ' + candidate.title);
      let matches: number = 0;
      let score: number = 0;
      for (const term of terms) {
        const pattern: RegExp = /^[a-z]/.test(term) ? new RegExp('(^|[^a-z0-9_])' + term.replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + '($|[^a-z0-9_])') : new RegExp(term);


        if (pattern.test(body) || pattern.test(heading)) { matches++; score += 1 + (pattern.test(heading) ? 0.5 : 0); }
      }
      // Require majority coverage so an incidental shared Chinese bigram is not evidence.


      if (matches / terms.length < 0.55) continue;
      hits.push(scoredKnowledgeHit(candidate, score / terms.length));
    }
    hits.sort((a: KnowledgeHit, b: KnowledgeHit) => b.score - a.score || a.index - b.index || (a.id === b.id ? 0 : a.id < b.id ? -1 : 1));
    const result: KnowledgeHit[] = [];
    let remaining: number = 18000;
    let seeds: number = 0;
    for (const hit of hits) {


      if (seeds >= Math.min(20, Math.floor(limit))) break;


      if (result.some((item: KnowledgeHit) => item.id === hit.id)) continue;
      const related: KnowledgeHit[] = [hit];
      const adjacent: KnowledgeHit[] = candidates.filter((item: KnowledgeHit) => item.documentId === hit.documentId && item.revisionId === hit.revisionId);
      const before: KnowledgeHit | undefined = adjacent.find((item: KnowledgeHit) => item.index === hit.index - 1);
      const after: KnowledgeHit | undefined = adjacent.find((item: KnowledgeHit) => item.index === hit.index + 1);
      const question: RegExp = /(例题|题目|已知[：:]|条件[：:]|Worked example|Given:)/i;
      const answer: RegExp = /^\s*(?:#{1,6}\s*)?(解答|答案|解析|证明|Solution|Answer)[\s：:]/i;


      if (question.test(hit.text) && after && answer.test(after.text)) related.push(after);


      if (answer.test(hit.text) && before && question.test(before.text)) related.unshift(before);
      const fresh: KnowledgeHit[] = related.filter((item: KnowledgeHit) => !result.some((saved: KnowledgeHit) => saved.id === item.id));
      const size: number = fresh.reduce((sum: number, item: KnowledgeHit) => sum + item.text.length, 0);
      // Context is atomic: do not return only a question when its answer exceeds the budget.
      // limit counts ranked seed hits; required source chunks can add entries up to the hard cap.


      if (size > remaining || result.length + fresh.length > 20) continue;
      for (const item of fresh) result.push(scoredKnowledgeHit(item, hit.score));
      remaining -= size; seeds++;
    }
    return result;
  }
}
