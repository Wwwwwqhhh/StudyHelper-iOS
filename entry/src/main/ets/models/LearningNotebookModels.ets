
export interface LearningMistake {
  subject: string;
  title: string;
  question: string;
  userAnswer: string;
  answer: string;
  explanation: string;
  knowledgePoints: string[];
  verdict: string;
}

export function parseLearningMistake(text: string): LearningMistake {


  if (text.length > 14000) throw new Error('题目记录过长');
  const value: LearningMistake = JSON.parse(text) as LearningMistake;


  if (!value || typeof value !== 'object' || Array.isArray(value)) throw new Error('题目记录无效');
  const values: string[] = [value.subject, value.title, value.question, value.userAnswer, value.answer, value.explanation];
  const limits: number[] = [80, 120, 4000, 1000, 4000, 3000];
  const names: string[] = ['subject','title','question','userAnswer','answer','explanation'];
  for (let i: number = 0; i < values.length; i++) {


    if (typeof values[i] !== 'string' || !values[i].trim() || values[i].length > limits[i]) throw new Error('题目字段为空或过长：' + names[i]);
  }


  if (!['wrong', 'unanswered'].includes(value.verdict)) throw new Error('只能记录明确答错或明确不会的题目');


  if (!Array.isArray(value.knowledgePoints) || value.knowledgePoints.length === 0 || value.knowledgePoints.length > 8 ||
    value.knowledgePoints.some((point: string): boolean => typeof point !== 'string' || !point.trim() || point.length > 100)) {
    throw new Error('请提供1—8个相关知识点');
  }
  return { subject: value.subject.trim(), title: value.title.trim(), question: value.question.trim(), userAnswer: value.userAnswer.trim(),
    answer: value.answer.trim(), explanation: value.explanation.trim(), knowledgePoints: value.knowledgePoints.map((point: string): string => point.trim()), verdict: value.verdict };
}

export function learningQuestionKey(question: string): string { return question.replace(/\s+/g, ''); }

function learningChoiceKey(text: string): string {
  const key: string=text.replace(/[\s,，、;；:：.。()（）]/g,'').toLowerCase();
  return /^(?:[0-9]{1,2}[a-h])+$|^[a-h]$/.test(key)?key:'';
}

export function sameLearningChoiceAnswer(response: string,original: string,question: string): boolean {
  const expected: string=learningChoiceKey(original);
  const answer: string=learningChoiceKey(response);


  if(!expected||!answer)return false;


  if(answer===expected)return true;

  const number: RegExpMatchArray|null=question.match(/第\s*([0-9]{1,2})\s*[题问]/);


  if(!number)return false;
  const pairs: RegExpMatchArray|null=expected.match(/[0-9]{1,2}[a-h]/g);
  const candidate: string=/^[a-h]$/.test(answer)?number[1]+answer:answer;
  return pairs!==null&&new RegExp('^'+number[1]+'[a-h]$').test(candidate)&&pairs.includes(candidate);
}

export function validateLearningEvidence(item: LearningMistake, userText: string, questions: string[]): void {
  const question: string = learningQuestionKey(item.question);
  const response: string = learningQuestionKey(item.userAnswer);
  const original: string = learningQuestionKey(userText);
  const sameChoice: boolean = sameLearningChoiceAnswer(item.userAnswer,userText,item.question);
  const choiceResponse: boolean=learningChoiceKey(item.userAnswer)!==''&&learningChoiceKey(userText)!=='';


  if (question.length < 3 || !questions.some((text: string): boolean => learningQuestionKey(text).includes(question)) ||
    (choiceResponse?!sameChoice:!original.includes(response))) throw new Error('题目或作答必须引用当前对话的真实文字，不能补造');
  const noAnswer: boolean = response.length <= 40 && !/[0-9=]/.test(response) && /不会|不懂|不知道|没有思路|没学过|做不出|想不出|不清楚/.test(response);


  if (item.verdict === 'unanswered' && !noAnswer) throw new Error('待巩固记录需要用户明确表示不会');


  if (item.verdict === 'wrong' && noAnswer) throw new Error('未作答不能当成答错，请记录为待巩固');
}

export function parseLearningMistakes(text: string): LearningMistake[] {


  if (text.length > 42000) throw new Error('本轮题目记录过长');
  const values: LearningMistake[] = JSON.parse(text) as LearningMistake[];


  if (!Array.isArray(values) || values.length > 3) throw new Error('每轮最多收录3道题');
  const items: LearningMistake[] = values.map((value: LearningMistake): LearningMistake => parseLearningMistake(JSON.stringify(value)));
  const keys: string[] = [];
  for (const item of items) {
    const key: string = learningQuestionKey(item.question);


    if (keys.includes(key)) throw new Error('本轮题目重复');
    keys.push(key);
  }
  return items;
}
