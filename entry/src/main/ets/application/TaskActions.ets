import { DemoCourse, DemoTask } from '../models/StudyModels';
import { StudyConversation } from '../models/StudyPersistenceModels';
import { StudyRepository } from '../services/StudyRepository';
import { createDemoTasks } from '../mock/PrototypeData';



export interface TaskActionsHost {
  tasks: DemoTask[];
  canWrite(): boolean;
  repository: StudyRepository | undefined;
  dataBusy: boolean;
  showNotice(text: string): void;
  draftTitle: string;
  editingTaskId: string;
  draftCourse: string;
  draftDeadline: string;
  draftPublished: string;
  draftStatus: string;
  draftScore: string;
  completionTaskId: string;
  completionStage: string;
  completionScore: string;
  draftController: TextInputController;
  sheet: string;
  taskFilter: number;
  switchTab(tab: number): void;
  pendingTask: boolean;
  chatReadOnly: boolean;
  sessionId: string;
  messageId: number;
  applyConversation(conversation: StudyConversation): void;
  refreshSessions(): Promise<void>;
  selectedDay: number;
  deletionId: string;
  deletionKind: string;
  activeCourse: DemoCourse;
}

export class TaskActions {
  static remainingTasks(host: TaskActionsHost): number {
    return host.tasks.filter((task: DemoTask) => task.status ? task.status === 'pending' : !task.done).length;
  }

  static async toggleTask(host: TaskActionsHost, id: string): Promise<void> {


    if (!host.canWrite() || host.repository === undefined) {
      return;
    }
    const task: DemoTask | undefined = host.tasks.find((item: DemoTask) => item.id === id);


    if (task === undefined) {
      return;
    }
    const status: string = task.status || (task.done ? 'completed' : 'pending');



    if (task.source || status==='completed') return;
    host.completionTaskId=id;
    host.completionScore='';
    host.completionStage='score';


    if (status==='pending') await TaskActions.completeTask(host);
  }

  static async completeTask(host: TaskActionsHost): Promise<void> {


    if (!host.canWrite() || !host.repository) return;
    const task: DemoTask | undefined = host.tasks.find(item => item.id===host.completionTaskId);


    if (!task || task.source || host.completionStage!=='score') return;
    host.dataBusy = true;
    try {
      await host.repository.confirmManualTaskDone(task.id);

      const status: string = 'awaiting_review';
      host.tasks=host.tasks.map((item: DemoTask): DemoTask => item.id===task.id ? {
        id:item.id,title:item.title,course:item.course,deadline:item.deadline,published:item.published,
        source:item.source,lastSyncedAt:item.lastSyncedAt,status:status,done:status==='completed'
      } : item);


      if (host.editingTaskId===task.id) { host.draftStatus=status;host.draftScore=''; }
      host.completionStage='score';
    } catch {
      host.showNotice('作业状态保存失败，原记录保留，请重试');
    } finally {
      host.dataBusy = false;
    }
  }

  static async gradeTask(host: TaskActionsHost): Promise<void> {


    if (!host.canWrite() || !host.repository || host.completionStage!=='score') return;
    const raw: string = host.completionScore.trim();


    if (!/^\d+(?:\.\d+)?$/.test(raw) || !Number.isFinite(Number(raw))) { host.showNotice('请填写有效得分，或选择暂不评分');return; }
    host.dataBusy=true;
    try {
      await host.repository.gradeManualTask(host.completionTaskId,Number(raw));
      const id: string = host.completionTaskId;
      host.tasks=host.tasks.map((item: DemoTask): DemoTask => item.id===id ? {
        id:item.id,title:item.title,course:item.course,deadline:item.deadline,published:item.published,
        status:'completed',done:true,score:Number(raw)
      } : item);


      if (host.editingTaskId===id) { host.draftStatus='completed';host.draftScore=raw; }
      host.completionStage='';host.completionTaskId='';host.completionScore='';
    } catch { host.showNotice('得分保存失败，请重试或暂不评分'); }
    finally { host.dataBusy=false; }
  }

  static closeCompletion(host: TaskActionsHost): void {


    if (host.dataBusy) return;
    host.completionStage='';host.completionTaskId='';host.completionScore='';
  }

  static async addManualTask(host: TaskActionsHost): Promise<void> {


    if (!host.canWrite() || host.repository === undefined) {
      return;
    }
    const title: string = host.draftTitle.trim();
    const existing: DemoTask | undefined = host.tasks.find(item => item.id===host.editingTaskId);


    if (existing?.source) { host.showNotice('学习通作业仅支持删除，请同步更新信息');return; }


    if (existing && !existing.source && existing.score!==undefined && !host.draftScore.trim()) {
      host.showNotice('已评分作业的得分不能为空');return;
    }


    if (host.draftScore.trim().length > 0 && (!/^\d+(?:\.\d+)?$/.test(host.draftScore.trim()) || !Number.isFinite(Number(host.draftScore)))) {
      host.showNotice('请填写有效得分'); return;
    }


    if (title.length === 0) {
      host.showNotice('先写下要做的事，再添加吧');
      return;
    }
    const task: DemoTask = {
      id: host.editingTaskId.length > 0 ? host.editingTaskId : 'manual-' + Date.now().toString() + '-' + Math.floor(Math.random()*1000000000).toString(),
      title: title,
      course: host.draftCourse.trim() || '我的学习清单',
      deadline: host.draftDeadline.trim() || '未设置截止时间',
      done:host.draftStatus !== 'pending' && !!host.draftScore.trim(),
      status:host.draftStatus==='pending' ? 'pending' : host.draftScore.trim() ? 'completed' : 'awaiting_review',published:host.draftPublished.trim(),
      score:host.draftStatus !== 'pending' && host.draftScore.trim() ? Number(host.draftScore) : undefined
    };
    host.dataBusy = true;
    try {


      if (host.editingTaskId.length > 0) {
        await host.repository.updateTask(task);
        host.tasks = host.tasks.map((item: DemoTask): DemoTask => item.id === task.id ? task : item);
      } else {
        await host.repository.addTask(task);
        host.tasks = host.tasks.concat([task]);
      }
      host.draftController.stopEditing();
      host.draftTitle = '';
      host.editingTaskId = '';
      host.sheet = '';
      host.taskFilter = 0;
      host.switchTab(2);
      host.showNotice('作业已保存到本机');
      host.tasks = await host.repository.listTasks();
    } catch {
      host.showNotice('作业保存失败，草稿保留，请重试');
    } finally {
      host.dataBusy = false;
    }
  }

  static async confirmTask(host: TaskActionsHost): Promise<void> {


    if (!host.pendingTask || !host.canWrite() || host.repository === undefined || host.chatReadOnly) {
      return;
    }
    const task: DemoTask = {
      id: 'agent-' + Date.now().toString(),
      title: '数据库实验报告',
      course: '数据库原理',
      deadline: '10月23日 · 周五 18:00',
      done: false
    };
    host.dataBusy = true;
    try {
      await host.repository.confirmDemoTask(host.sessionId, task, {
        id: host.messageId + 1,
        role: 'assistant',
        text: '已将演示作业“数据库实验报告”保存到本机。\n这是固定示例流程，不是真实 Agent 工具。'
      });
      host.tasks = await host.repository.listTasks();
      host.applyConversation(await host.repository.openSession(host.sessionId));
      await host.refreshSessions();
    } catch {
      host.showNotice('确认保存失败，未重复添加，请重试');
    } finally {
      host.dataBusy = false;
    }
  }

  static async resetDemo(host: TaskActionsHost): Promise<void> {


    if (!host.canWrite() || host.repository === undefined) {
      return;
    }
    host.dataBusy = true;
    try {
      await host.repository.restoreExampleTasks(createDemoTasks());
      host.tasks = await host.repository.listTasks();
      host.selectedDay = 0;
      host.taskFilter = 0;
      host.sheet = '';
      host.showNotice('示例作业已恢复，个人作业与会话保留');
    } catch {
      host.showNotice('示例作业恢复失败，请重试');
    } finally {
      host.dataBusy = false;
    }
  }

  static openEditTask(host: TaskActionsHost, task: DemoTask): void {
    host.editingTaskId = task.id;


    if (task.source) { TaskActions.requestDeleteTask(host);return; }
    host.draftTitle = task.title;
    host.draftCourse = task.course;
    host.draftDeadline = task.deadline;
    host.draftPublished = task.published || '';
    host.draftStatus = task.status || (task.done ? 'completed' : 'pending');
    host.draftScore = task.score === undefined ? '' : task.score.toString();
    host.sheet = 'task';
  }

  static requestDeleteTask(host: TaskActionsHost): void {
    host.deletionId = host.editingTaskId;
    host.deletionKind = 'task';
  }

  static async deleteTask(host: TaskActionsHost): Promise<void> {


    if (!host.canWrite() || host.repository === undefined || host.editingTaskId.length === 0) {
      return;
    }
    host.dataBusy = true;
    try {
      await host.repository.deleteTask(host.editingTaskId);
      host.tasks = host.tasks.filter((item: DemoTask) => item.id !== host.editingTaskId);
      host.editingTaskId = '';
      host.sheet = '';
      host.showNotice('作业已从本机删除');
    } catch {
      host.showNotice('作业删除失败，原记录保留，请重试');
    } finally {
      host.dataBusy = false;
    }
  }

  static async clearAllTasks(host: TaskActionsHost): Promise<void> {


    if (!host.canWrite() || !host.repository) return;
    host.dataBusy=true;
    try {
      await host.repository.deleteAllTasks();
      host.tasks=[];
      TaskActions.clearTaskDraft(host);
      host.completionStage='';host.completionTaskId='';host.completionScore='';
      host.taskFilter=0;host.sheet='';
      host.showNotice('全部作业已清空，课表和历史会话保留');
    } catch { host.showNotice('清空失败，原作业保留，请重试'); }
    finally { host.dataBusy=false; }
  }

  static clearTaskDraft(host: TaskActionsHost): void {
    host.editingTaskId = '';
    host.draftTitle = '';
    host.draftCourse = '';
    host.draftDeadline = '';
    host.draftPublished = '';
    host.draftStatus = 'pending';
    host.draftScore = '';
  }

  static openCourse(host: TaskActionsHost, course: DemoCourse): void {
    TaskActions.clearTaskDraft(host);
    host.activeCourse = course;
    host.sheet = 'course';
  }

  static openTaskSheet(host: TaskActionsHost): void {
    TaskActions.clearTaskDraft(host);
    host.sheet = 'task';
  }

  static async cancelTask(host: TaskActionsHost): Promise<void> {


    if (!host.canWrite() || host.repository === undefined || !host.pendingTask) {
      return;
    }
    host.dataBusy = true;
    try {
      await host.repository.cancelDemoTask(host.sessionId, {
        id: host.messageId + 1,
        role: 'assistant',
        text: '已取消，没有添加作业。随时可以重新开始。'
      });
      host.applyConversation(await host.repository.openSession(host.sessionId));
      await host.refreshSessions();
    } catch {
      host.showNotice('取消状态保存失败，请重试');
    } finally {
      host.dataBusy = false;
    }
  }
}
