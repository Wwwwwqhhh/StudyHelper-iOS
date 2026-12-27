import { DemoCourse, DemoTask, AIStudyContext } from '../models/StudyModels';

export function createAIStudyContextText(courses: DemoCourse[], tasks: DemoTask[]): string {

  const context: AIStudyContext = {
    remainingTaskCount: tasks.filter((task: DemoTask): boolean => task.status ? task.status === 'pending' : !task.done).length,
    tasksTruncated: tasks.length > 50, coursesTruncated: courses.length > 30,
    courses: courses.slice(0, 30), tasks: tasks.slice(0, 50)
  };

  while (JSON.stringify(context).length > 8000 && context.tasks.length > 0) {
    context.tasks.pop();
    context.tasksTruncated = true;
  }
  while (JSON.stringify(context).length > 8000 && context.courses.length > 0) {
    context.courses.pop();
    context.coursesTruncated = true;
  }
  return JSON.stringify(context);
}
