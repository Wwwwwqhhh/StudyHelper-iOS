

export interface DemoCourse {
  id: string;
  title: string;
  location: string;
  start: string;
  end: string;
  day: number;
  category: string;
  color: string;
  teacher?: string;
  weeksText?: string;
  sectionsText?: string;
}

export interface DemoTask {

  id: string;
  title: string;
  course: string;
  deadline: string;
  done: boolean;
  status?: string;
  published?: string;
  score?: number;
  source?: string;
  lastSyncedAt?: number;
}

export interface DemoMessage {

  id: number;
  role: string;
  text: string;
  createdAt?: number;
  status?: string;
  importActionId?: string;
  importActionState?: string;
  importCallId?: string;
}

export interface DemoChatReply {
  text: string;
  taskStage: number;
  pendingTask: boolean;
}

export interface AIStudyContext {
  courses: DemoCourse[];
  tasks: DemoTask[];
  remainingTaskCount: number;
  tasksTruncated: boolean;
  coursesTruncated: boolean;
}
