
import { DemoMessage } from './StudyModels';


export interface PendingStudyReply {
  tutoringStateJson?: string;
  learningMistakesJson?: string;
  sessionId: string;
  userId: number;
  generation: number;
  reply: DemoMessage;
  success: boolean;
  stage: number;
  pending: boolean;
}
