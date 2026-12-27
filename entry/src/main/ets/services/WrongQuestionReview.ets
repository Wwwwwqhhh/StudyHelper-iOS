import { WrongQuestionReviewState } from '../models/WrongQuestionModels';

const REVIEW_DAY: number = 86400000;
export function scheduleWrongQuestionReview(prior: WrongQuestionReviewState, correct: boolean, now: number): WrongQuestionReviewState {

  if (correct && prior.lastGradedAt !== null && now >= prior.lastGradedAt && now-prior.lastGradedAt < REVIEW_DAY) {
    return { ease: prior.ease, repetitions: prior.repetitions, intervalDays: prior.intervalDays,
      dueAt: prior.dueAt, wrongCount: prior.wrongCount, lastGradedAt: prior.lastGradedAt };
  }
  const quality: number = correct ? 4 : 1;
  const delta: number = 5-quality;
  const ease: number = Math.max(1.3, prior.ease+0.1-delta*(0.08+delta*0.02));
  const interval: number = !correct || prior.repetitions === 0 ? 1 : prior.repetitions === 1 ? 6 : Math.ceil(prior.intervalDays*prior.ease);
  return { ease, repetitions: correct ? prior.repetitions+1 : 0, intervalDays: interval,
    dueAt: now+interval*REVIEW_DAY, wrongCount: prior.wrongCount+(correct ? 0 : 1), lastGradedAt: now };
}
