
export interface TutoringState {
  topic: string;
  foundation: string;
  currentPoint: string;
  coveredPoints: string[];
  reviewPoints: string[];
  phase: string;
  summary: string;
}

export function initialTutoringState(): TutoringState {
  return { topic: '', foundation: '', currentPoint: '', coveredPoints: [], reviewPoints: [], phase: 'clarifying', summary: '' };
}

export function parseTutoringState(text: string): TutoringState {
  if (text.length > 12000) throw new Error('学习记录过长');
  const value: TutoringState = JSON.parse(text) as TutoringState;
  if (value === null || typeof value !== 'object' ||
    !['clarifying', 'teaching', 'checking', 'reviewing', 'ended'].includes(value.phase)) throw new Error('学习阶段无效');
  for (const field of [value.topic, value.foundation, value.currentPoint, value.summary]) {
    if (typeof field !== 'string' || field.length > 1000) throw new Error('学习记录字段无效');
  }
  for (const points of [value.coveredPoints, value.reviewPoints]) {
    if (!Array.isArray(points) || points.length > 30 || points.some((point: string): boolean =>
      typeof point !== 'string' || point.length === 0 || point.length > 200)) throw new Error('知识点列表无效');
  }
  return { topic: value.topic, foundation: value.foundation, currentPoint: value.currentPoint,
    coveredPoints: value.coveredPoints.slice(), reviewPoints: value.reviewPoints.slice(), phase: value.phase, summary: value.summary };
}
