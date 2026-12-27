
import { DemoChatReply } from '../models/StudyModels';
import { COURSE_TOOLS_ENABLE_HINT, needsCourseImportGuidance } from './CourseImportGuidance';


export function generateDemoReply(
  text: string,
  taskStage: number,
  pendingTask: boolean,
  remainingTaskCount: number
): DemoChatReply {
  if (/(?:我|你)可以做什么|你能做什么/.test(text)) {
    return {text:'连接 AI 后，我可以解释课程知识、帮助理解题目，并在开启工具调用后发起课表导入、查询本地课程和作业，以及同步本学期学习通作业（需先在设置登录学习通）。\n\n按课程自动出题的专门流程和错题本尚待开发。当前是预设回复模式，请通过“设置 → AI 连接设置”配置模型、密钥，并在“AI 工具权限”授权后使用真实 AI。',taskStage:taskStage,pendingTask:pendingTask};
  }
  if (pendingTask) {
    return {
      text: '先确认或取消下面的作业卡片吧，避免重复添加。',
      taskStage: taskStage,
      pendingTask: true
    };
  }
  if (taskStage === 1) {
    return {
      text: '收到。这个演示固定使用“10月23日，周五 18:00”，暂不解析输入的日期。\n请确认下面的内容，再加入作业清单。',
      taskStage: 2,
      pendingTask: true
    };
  }
  if (needsCourseImportGuidance(text)) {
    return { text: '请先获取并选择模型，保存连接。' + COURSE_TOOLS_ENABLE_HINT,
      taskStage: taskStage, pendingTask: false };
  }
  if (text.includes('课') || text.includes('安排')) {
    return {
      text: '请在“课表”页查看已导入的真实课程。当前学伴不自动读取或上传你的教务课表，也不会用固定示例冒充真实安排。',
      taskStage: taskStage,
      pendingTask: false
    };
  }
  if (text.includes('未完成') || text.includes('还剩')) {
    return {
      text: '本次体验还有 ' + remainingTaskCount.toString() +
        ' 项未完成作业。点开“作业”页就能查看，勾选后这里的数量也会更新。',
      taskStage: taskStage,
      pendingTask: false
    };
  }
  if (text.includes('作业') || text.includes('报告')) {
    return {
      text: '我们来试试两步记作业。\n示例标题是“数据库实验报告”。它什么时候截止？\n\n可以输入“周五 18:00”继续演示。',
      taskStage: 1,
      pendingTask: false
    };
  }
  return {
    text: '我收到了你的想法。这是预设回复，并没有调用真实 AI。\n\n可以试试“今天有什么课？”、“还有哪些未完成作业？”或“帮我记一项作业”。',
    taskStage: taskStage,
    pendingTask: false
  };
}
