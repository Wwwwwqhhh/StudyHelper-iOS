import { CourseImportDraft } from '../models/CourseImportModels';
import { resolveMissingCourseWeeks } from './CourseImportService';

export interface CourseTaskBinding {
  taskId: string;
  runId: string;
  snapshotId: string;
  configVersion: string;
  candidateVersion: number;
}



export class CourseImportTaskService {
  private taskId: string = '';
  private commitId: string = '';
  private sessionId: string = '';
  private actionId: string = '';
  private sequence: number = 0;
  private binding: CourseTaskBinding | undefined = undefined;
  private candidate: CourseImportDraft | undefined = undefined;
  private confirmation: string = '';
  private receipt: string = '';
  private state: string = 'idle';

  start(commitId: string, actionId: string, sessionId: string): void {
    this.taskId = actionId || commitId;
    this.commitId = commitId; this.actionId = actionId; this.sessionId = sessionId;
    this.binding = undefined; this.candidate = undefined; this.confirmation = ''; this.receipt = '';
    this.state = 'browsing';
  }

  bind(commitId: string, snapshotId: string, configVersion: string): CourseTaskBinding {


    if (commitId !== this.commitId || ['saved', 'cancelled'].includes(this.state)) throw new Error('导入任务已失效，请重新打开导入页。');
    this.candidate = undefined; this.confirmation = '';
    this.binding = { taskId: this.taskId, runId: this.taskId + '-run-' + (++this.sequence).toString(),
      snapshotId: snapshotId, configVersion: configVersion, candidateVersion: 0 };
    this.state = 'awaiting_upload';
    return this.copyBinding();
  }

  private copyBinding(): CourseTaskBinding {
    return JSON.parse(JSON.stringify(this.binding)) as CourseTaskBinding;
  }

  private matches(binding: CourseTaskBinding): boolean {

    return this.binding !== undefined && JSON.stringify(binding) === JSON.stringify(this.binding);
  }

  recognize(binding: CourseTaskBinding): void {


    if (!this.matches(binding) || this.state !== 'awaiting_upload') throw new Error('识别授权已过期，请重新读取。');
    this.state = 'recognizing';
  }

  preview(binding: CourseTaskBinding, draft: CourseImportDraft): CourseTaskBinding {


    if (!this.matches(binding) || !['recognizing', 'awaiting_upload'].includes(this.state)) throw new Error('候选所属运行已失效，请重新读取。');
    this.candidate = JSON.parse(JSON.stringify(draft)) as CourseImportDraft;


    if (this.binding !== undefined) this.binding.candidateVersion += 1;
    this.state = draft.entries.some((entry): boolean => entry.weeks.length === 0) ? 'awaiting_weeks' : 'awaiting_save';
    return this.copyBinding();
  }

  confirm(binding: CourseTaskBinding, configVersion: string, draft: CourseImportDraft, date: string): void {


    if (!this.matches(binding) || configVersion !== binding.configVersion || this.candidate === undefined ||
      !['awaiting_weeks', 'awaiting_save', 'confirmed'].includes(this.state)) throw new Error('页面、连接或候选已变化，请重新读取并确认。');
    this.validateDraft(draft);
    this.confirmation = JSON.stringify({ draft: draft, date: date });
    this.state = 'confirmed';
  }

  private validateDraft(draft: CourseImportDraft): void {



    if (this.candidate === undefined) throw new Error('候选已失效。');
    let expected: CourseImportDraft = this.candidate;
    const missingIndex: number = expected.entries.findIndex((entry): boolean => entry.weeks.length === 0);


    if (missingIndex >= 0) {
      const weeks: number[] = draft.entries[missingIndex]?.weeks || [];


      if (weeks.length === 0) throw new Error('请先补全缺失周次。');
      expected = resolveMissingCourseWeeks(expected, weeks[0], weeks[weeks.length - 1]);
    }


    if (JSON.stringify(expected) !== JSON.stringify(draft)) throw new Error('课程或周次已变化，请重新核对候选。');
  }

  supplement(binding: CourseTaskBinding, draft: CourseImportDraft): CourseTaskBinding {


    if (!this.matches(binding) || !['awaiting_weeks', 'awaiting_save', 'confirmed'].includes(this.state)) throw new Error('补充所属候选已变化，请重新读取。');
    this.validateDraft(draft);


    if (this.binding !== undefined) this.binding.candidateVersion += 1;
    this.confirmation = ''; this.state = 'awaiting_save';
    return this.copyBinding();
  }

  fail(binding: CourseTaskBinding): void {


    if (this.matches(binding) && ['recognizing', 'awaiting_upload'].includes(this.state)) this.state = 'failed';
  }

  requireConfirmation(commitId: string, draft: CourseImportDraft, date: string, actionId: string = '', sessionId: string = ''): void {



    if (commitId !== this.commitId || actionId !== this.actionId || sessionId !== this.sessionId ||
      this.state !== 'confirmed' || this.confirmation !== JSON.stringify({ draft: draft, date: date }))
      throw new Error('保存确认已失效。');
  }

  saved(commitId: string, receipt: string): void {


    if (commitId !== this.commitId || receipt.length === 0) return;
    this.receipt = receipt; this.state = 'saved'; this.candidate = undefined;
  }

  invalidate(commitId: string): void {


    if (commitId !== this.commitId || this.state === 'saved') return;
    this.binding = undefined; this.candidate = undefined; this.confirmation = ''; this.state = 'browsing';
  }

  cancel(commitId: string): void {


    if (commitId !== this.commitId || this.state === 'saved') return;
    this.invalidate(commitId); this.state = 'cancelled';
  }

  status(): string { return this.state; }
}

export const courseImportTasks: CourseImportTaskService = new CourseImportTaskService();
