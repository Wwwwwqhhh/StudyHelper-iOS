import { AIToolDefinition, AIJsonSchema } from '../models/AIChatModels';
import { LearningMistake, parseLearningMistake, parseLearningMistakes, validateLearningEvidence, learningQuestionKey } from '../models/LearningNotebookModels';
import { AgentToolExecutor } from './AgentModels';

interface LearningNotebookQuery { folderId: number; subject: string; }
interface LearningNotebookPending { pendingCount: number; }
interface LearningAnswerReview { verdict: string; mistakes: LearningMistake[]; feedback: string; }
interface LearningQuestionSource { sourceIndex: number; question: string; truncated: boolean; }
interface LearningMistakeSelection { sourceIndex: number; subject: string; title: string; correctAnswer?: string; answer?: string; explanation: string; knowledgePoints: string[]; verdict: string; }

export function learningNotebookValidationReason(error: Error): string {
  const message: string=error.message||'';

  return message.length<=100&&/^(题目|作答核对|正确答案|判定与|核对题目|本轮|待巩固记录|未作答不能|只能记录|请提供|答错核对|答对判定)/.test(message)?message:'核对参数格式不符合工具要求';
}

export function learningAnswerReviewDefinition(): AIToolDefinition {
  const properties: Record<string, AIJsonSchema> = {};
  properties['verdict'] = { type: 'string', enum: ['not_answering', 'correct', 'wrong', 'unanswered', 'uncertain'] };
  properties['mistakes'] = { type: 'array', items: learningNotebookDefinitions()[1].function.parameters,
    description: '答错或明确不会时提供全部对应记录；正确、不是作答或无法确认时为空数组。' };
  properties['feedback'] = { type: 'string', description: '用真实题目与作答说明判定依据；不要出新题，不编造作答。' };
  return { type: 'function', function: { name: 'review_learning_answer',
    description: '独立核对本轮作答，包括回答前题，以及本轮同时给出题目和答案；补救遗漏的错题收录。不能仅因助手跳到新题就判为正确。',
    parameters: { type: 'object', properties: properties, required: ['verdict', 'mistakes', 'feedback'], additionalProperties: false } } };
}

export function learningNotebookDefinitions(): AIToolDefinition[] {
  const query: Record<string, AIJsonSchema> = {};
  query['folderId'] = { type: 'integer', description: '0表示列出错题夹；读取内容时使用查询得到的真实错题夹ID。' };
  query['subject'] = { type: 'string', description: '列错题夹时按夹名筛选，同时包括学习对话错题；读夹时按科目或知识点关键词筛选题目，空字符串不限。' };
  const record: Record<string, AIJsonSchema> = {};
  ['subject', 'title', 'explanation'].forEach((field: string): void => { record[field] = { type: 'string' }; });
  record['explanation'] = { type:'string', description:'错题创建时即保存到不可修改的“答案”中，必须给出完整具体解法：列出题目条件、所用公式、分步推导或计算、答案核对，再指出用户误区。不要仅写“答错”或只给正确选项。' };
  record['correctAnswer'] = { type: 'string', description: '正确答案或参考解答，绝不是用户的错误作答；单选题填写正确选项及对应数值，并与explanation一致。用户作答由应用读取，不要在此复述错误选项。' };
  record['sourceIndex'] = { type: 'integer', description: '使用系统提供的真实题目编号，不要重新抄写或改写题目和用户作答。应用会直接保存对应原题与本轮原始作答。' };
  record['knowledgePoints'] = { type: 'array', items: { type: 'string' }, description: '从本题实际作答确定的1—8个待巩固知识点。' };
  record['verdict'] = { type: 'string', enum: ['wrong', 'unanswered'], description: 'wrong仅用于明确答错；用户明确说不会且未作答时用unanswered，不能伪造错误次数。' };
  return [
    { type: 'function', function: { name: 'query_learning_notebook', description: '按需读取本地错题夹及有限题目摘要，了解本轮复习相关的薄弱点；先查夹名再按ID读取，不读取图片或全部历史，不据此断言用户长期掌握程度。',
      parameters: { type: 'object', properties: query, required: ['folderId', 'subject'], additionalProperties: false } } },
    { type: 'function', function: { name: 'record_learning_mistake', description: '仅暂存本轮对话中明确答错或明确不会的题目，提供题目原文、用户本轮作答原文、正确解答、判错依据和相关知识点。与回答一起保存到学习对话错题夹，没有该夹会自动创建。不能保存未作答的普通练习或正确答案。',
      parameters: { type: 'object', properties: record,
        required: ['sourceIndex', 'subject', 'title', 'correctAnswer', 'explanation', 'knowledgePoints', 'verdict'], additionalProperties: false } } }
  ];
}

export class LearningNotebookTools implements AgentToolExecutor {
  drafts: LearningMistake[] = [];
  private reads: number = 0;
  private query: (folderId: number, subject: string) => Promise<string>;
  private userText: string;
  private questions: string[];
  private sources: LearningQuestionSource[] = [];
  constructor(query: (folderId: number, subject: string) => Promise<string>, userText: string, questions: string[]) {
    this.query = query; this.userText = userText; this.questions = questions;
    for (const text of questions.slice(-4)) {
      const clean: string = text.split(/\n\n(?:本轮作答|本轮学习进度|错题本：)/)[0];
      const headings: RegExp = /^(?:#{1,6}\s*)?(?:[✅📝]\s*)?(?:\*\*)?(?:第\s*[0-9一二三四五六七八九十]+\s*[题问]|题(?:目)?\s*[：:]|(?:例题|练习题|理解检查|小测|问题)\s*[：:])/gm;
      const starts: number[] = [];
      let match: RegExpExecArray | null;
      while ((match = headings.exec(clean)) !== null) starts.push(match.index);


      if (starts.length === 0) starts.push(0);
      for (let i: number = 0; i < starts.length; i++) {
        const question: string = clean.slice(starts[i],i + 1 < starts.length ? starts[i+1] : clean.length).trim();


        if (question.length < 3) continue;
        this.sources.push({ sourceIndex: this.sources.length, question: question.slice(0,4000), truncated: question.length > 4000 });
      }
    }
  }
  sourceContext(): string { return JSON.stringify({ currentAnswer: this.userText, questions: this.sources }); }
  private resolveMistake(value: LearningMistakeSelection | LearningMistake): LearningMistake {
    const selection: LearningMistakeSelection = value as LearningMistakeSelection;



    if (selection.sourceIndex === undefined) {
      const legacy: LearningMistake = value as LearningMistake;


      if (typeof legacy.question === 'string' && typeof legacy.userAnswer === 'string') {
        validateLearningEvidence(legacy,this.userText,this.questions);
        const compatible: LearningMistake = { subject: legacy.subject || '未指定科目', title: (legacy.title || legacy.question.slice(0,60)).slice(0,120),
          question: legacy.question, userAnswer: this.userText, answer: selection.correctAnswer || legacy.answer,
          explanation: legacy.explanation, knowledgePoints: legacy.knowledgePoints, verdict: legacy.verdict };
        return parseLearningMistake(JSON.stringify(compatible));
      }
      throw new Error('题目编号缺失');
    }


    if (!Number.isSafeInteger(selection.sourceIndex) || selection.sourceIndex < 0 || selection.sourceIndex >= this.sources.length) throw new Error('题目编号无效');
    const source: LearningQuestionSource = this.sources[selection.sourceIndex];


    if (source.truncated) throw new Error('题目过长，无法完整自动收录');
    const item: LearningMistake = { subject: typeof selection.subject === 'string' && selection.subject.trim() ? selection.subject.trim().slice(0,80) : '未指定科目',
      title: typeof selection.title === 'string' && selection.title.trim() ? selection.title.trim().slice(0,120) : source.question.slice(0,60), question: source.question, userAnswer: this.userText,
      answer: selection.correctAnswer || selection.answer || '', explanation: selection.explanation, knowledgePoints: selection.knowledgePoints, verdict: selection.verdict };
    return parseLearningMistake(JSON.stringify(item));
  }
  private conflictingChoice(item: LearningMistake): boolean {


    if (item.verdict !== 'wrong' || !/^[a-h]$/i.test(item.userAnswer.trim()) || !/[A-D][.、:：]\s*\S/.test(item.question)) return false;
    const option: RegExpMatchArray | null = item.answer.trim().match(/^([a-h])(?:$|\s|[.、:：()（）,，])/i);
    return option !== null && option[1].toLowerCase() === item.userAnswer.trim().toLowerCase();
  }
  applyReview(args: string): string {


    if (args.length > 45000) throw new Error('作答核对过长');
    const value: LearningAnswerReview = JSON.parse(args) as LearningAnswerReview;


    if (!value || !['not_answering','correct','wrong','unanswered','uncertain'].includes(value.verdict) ||
      typeof value.feedback !== 'string' || value.feedback.length > 2000) throw new Error('作答核对无效');


    if (!Array.isArray(value.mistakes) || value.mistakes.length > 3) throw new Error('核对题目数量无效');
    const resolved: LearningMistake[] = value.mistakes.map((item: LearningMistake): LearningMistake => this.resolveMistake(item));
    const items: LearningMistake[] = parseLearningMistakes(JSON.stringify(resolved));
    const needsRecord: boolean = ['wrong','unanswered'].includes(value.verdict);


    if (needsRecord !== (items.length > 0)) throw new Error('判定与错题记录不一致');


    if (items.length + this.drafts.length > 3) throw new Error('本轮最多收录3道题');


    if (value.verdict === 'wrong' && !items.some((item: LearningMistake): boolean => item.verdict === 'wrong')) throw new Error('答错核对缺少实际错题');


    if (value.verdict === 'correct' && !value.feedback.trim()) throw new Error('答对判定需要依据');
    for (const item of items) {


      if (this.conflictingChoice(item)) throw new Error('正确答案不能与被判错的单选作答相同');


      if (value.verdict === 'unanswered' && item.verdict !== 'unanswered') throw new Error('题目判定不一致');
      validateLearningEvidence(item,this.userText,this.questions);
    }

    this.drafts = this.drafts.concat(items);
    return value.verdict;
  }
  async execute(name: string, args: string, callId: string): Promise<string> {


    if (!callId) throw new Error('错题工具调用标识缺失');


    if (name === 'query_learning_notebook') {
      const value: LearningNotebookQuery = JSON.parse(args) as LearningNotebookQuery;


      if (!value || typeof value !== 'object' || Object.keys(value).length !== 2 ||
        !Number.isSafeInteger(value.folderId) || value.folderId < 0 || typeof value.subject !== 'string' || value.subject.length > 80) throw new Error('错题夹查询参数无效');


      if (++this.reads > 3) return JSON.stringify({ status: 'empty', data: null, message: '本轮最多查询3次错题本，请依据已有资料继续。', actionId: '' });
      return this.query(value.folderId, value.subject.trim());
    }


    if (name !== 'record_learning_mistake') throw new Error('未知错题工具');
    const item: LearningMistake = this.resolveMistake(JSON.parse(args) as LearningMistakeSelection);


    if (this.conflictingChoice(item)) return JSON.stringify({ status: 'empty', data: null,
      message: '候选未保存：correctAnswer与被判错的单选作答相同。请重新核对正确选项和解答后调用，不要将用户的错误选项当作正确答案。', actionId: '' });
    validateLearningEvidence(item, this.userText, this.questions);
    const duplicate: LearningMistake | undefined = this.drafts.find((draft: LearningMistake): boolean => learningQuestionKey(draft.question) === learningQuestionKey(item.question));


    if (duplicate) return JSON.stringify({ status: 'ok', data: null, message: '本轮已暂存该题，不重复收录。', actionId: '' });


    if (this.drafts.length >= 3) throw new Error('本轮最多收录3道题');
    this.drafts.push(item);
    const data: LearningNotebookPending = { pendingCount: this.drafts.length };
    return JSON.stringify({ status: 'ok', data: data, message: '题目已暂存，回答保存时将自动复用或创建错题夹；尚未实际写入。', actionId: '' });
  }
}
