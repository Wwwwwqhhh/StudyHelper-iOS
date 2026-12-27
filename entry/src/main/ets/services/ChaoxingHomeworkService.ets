import { DemoTask } from '../models/StudyModels';
import { CourseSchedule } from '../models/CourseImportModels';
import { StudyRepository } from './StudyRepository';
import { loadAgentGraph, NativeAgentGraph, NativeAgentPorts } from '../agent/NativeAgentEnvironment';
import { AgentModelBridge } from '../agent/AgentModelBridge';
import { AIToolDefinition } from '../models/AIChatModels';

export interface HomeworkSiteItem { title: string; url: string; status: string; key: string; description?: string; }
export interface HomeworkSitePage {
  kind: string; account: string; next: string; title: string; term: string;
  items: HomeworkSiteItem[]; total: number; score: string; published: string; deadline: string;
}
export interface HomeworkCourseResult { course: string; status: string; message: string; }
export interface HomeworkRunResult { runId: string; cancelled: boolean; results: HomeworkCourseResult[]; summary?: string; error?: string; pendingCourses?: string[]; modelCalls?: number; toolCalls?: number; }
export class HomeworkSiteError extends Error {
  code: string;
  constructor(code: string,message: string) { super(message);this.code=code; }
}
interface HomeworkBatch { status: string; course: string; key: string; tasks: DemoTask[]; message: string; }
interface HomeworkCheckpoint { goalId: string; userText: string; finished: boolean; }

export function isHomeworkSyncIntent(text: string): boolean {
  return (/学习通|超星/.test(text) && /同步|导入|更新/.test(text) || /同步.{0,20}作业|作业.{0,20}同步/.test(text)) && /作业/.test(text) &&
    !/不要|别|不想|不需要|如何|怎么|能否|能不能|可以吗|原理|[?？]/.test(text);
}
export function homeworkSiteUrl(value: string): boolean {
  return /^https:\/\/([a-z0-9-]+\.)*chaoxing\.com(?::443)?(?:\/|$)/i.test(value);
}
export function homeworkRemoteId(url: string, field: string): string {
  const match: RegExpMatchArray | null = url.match(new RegExp('[?&]' + field + '=(\\d+)(?:&|$)', 'i'));
  return match === null ? '' : match[1];
}
export function homeworkStatus(value: string): string {
  const state: string = value.trim().replace(/\s+/g,' ');
  if (/^(未交|未完成|待做|待提交|已打回|to be submitted)$/i.test(state)) return 'pending';
  if (/^(待批阅|待批改|已提交待批阅|to be marked)$/i.test(state)) return 'awaiting_review';
  if (/^(已完成|已批阅|已批改|completed|marked)$/i.test(state)) return 'completed';
  throw new Error('Unknown homework state');
}

// Executed inside the site's Web session. Never returns password/Cookie/form data.
export const HOMEWORK_PAGE_SCRIPT: string = `(function(){
var out={kind:'unknown',account:'',next:'',title:'',term:'',items:[],total:-1,score:'',published:'',deadline:''};
function text(e){return e?(e.innerText||e.textContent||'').trim():'';}
function safe(u){try{var a=document.createElement('a');a.href=u;return a.protocol==='https:'&&/(^|\\.)chaoxing\\.com$/.test(a.hostname)?a.href:'';}catch(e){return '';}}
function param(u,k){var q=(u.split('?')[1]||'').split('&');for(var i=0;i<q.length;i++){var p=q[i].split('=');if(p[0].toLowerCase()===k.toLowerCase()&&/^[0-9]+$/.test(p[1]||''))return p[1];}return '';}
if(document.getElementById('zne_kc_icon')){out.kind='space';var f=Array.from(document.querySelectorAll('iframe')).find(function(n){return /visit\\/interaction/.test(n.src);});out.next=f?safe(f.src):'';}
var cards=Array.from(document.querySelectorAll('[id^="course_"]'));
if(cards.length){out.kind='courses';cards.forEach(function(c){var a=c.querySelector('h3 a');if(!a)return;var u=safe(a.href);var course=param(u,'courseid'),cl=param(u,'clazzid');if(course&&cl){out.account=param(u,'cpi')||out.account;out.items.push({title:text(a),url:u,status:'',key:course+':'+cl,description:text(c).slice(0,240)});}});out.total=out.items.length;}
var workFrame=document.querySelector('iframe[name="frame_content-zy"]');
if(workFrame){out.kind='course';out.next=safe(workFrame.src);}
else if(/\\/mycourse\\/stu(?:\\?|$)/.test(location.href)){out.kind='course';var menu=Array.from(document.querySelectorAll('a')).find(function(a){return text(a)==='作业';});if(menu)menu.click();}
var list=document.querySelector('[aria-label="作业列表"]');
if(list||/\\/work\\/list/.test(location.pathname)){
var all=document.querySelector('input[name="group-radio"][data="0"]');if(all&&!all.checked){all.click();out.kind='loading';return JSON.stringify(out);}
out.kind='works';out.term=text(document.querySelector('h2'));var body=text(document.body);var n=body.match(/(?:^|\\s)(\\d+)\\s*\\/\\s*(\\d+)(?:\\s|$)/);if(n)out.total=Number(n[2]);
Array.from(document.querySelectorAll('li[data][role="link"]')).forEach(function(li){var u=safe(li.getAttribute('data'));var ps=li.querySelectorAll('p');var title=text(ps[0]),status=text(ps[1]);if(u&&title)out.items.push({title:title,url:u,status:status,key:param(u,'workId')});});
if(/暂无作业/.test(body)&&out.items.length===0)out.total=0;
var next=Array.from(document.querySelectorAll('a')).find(function(a){return /^(下一页|下页|>)$/.test(text(a))&&!/disabled/.test(a.className);});out.next=next?safe(next.getAttribute('href')||''):'';
}
var title=document.querySelector('.mark_title');if(title){out.kind='detail';out.title=text(title);var head=title.parentElement;out.score=text(head.querySelector('.resultNum i')||head.querySelector('.resultNum'));var times=head.querySelectorAll('.infoHead p em');if(times.length>=2){out.deadline=text(times[1]);out.published=text(times[0]);}var published=Array.from(head.querySelectorAll('p,span')).find(function(n){return /^发布时间[:：]/.test(text(n));});if(published)out.published=text(published).replace(/^发布时间[:：]\\s*/,'');}
if(document.querySelector('input[type="password"]'))out.kind='login';
return JSON.stringify(out);})()`;

export interface HomeworkSitePort {
  read(url: string, kind: string): Promise<HomeworkSitePage>;
  choose(title: string, candidates: HomeworkSiteItem[]): Promise<HomeworkSiteItem | undefined>;
  progress(text: string): void;
}

export class CallbackHomeworkSitePort implements HomeworkSitePort {
  private reader: (url: string, kind: string) => Promise<HomeworkSitePage>;
  private picker: (title: string, items: HomeworkSiteItem[]) => Promise<HomeworkSiteItem | undefined>;
  private reporter: (text: string) => void;
  constructor(reader: (url: string, kind: string) => Promise<HomeworkSitePage>,
    picker: (title: string, items: HomeworkSiteItem[]) => Promise<HomeworkSiteItem | undefined>, reporter: (text: string) => void) {
    this.reader=reader;this.picker=picker;this.reporter=reporter;
  }
  read(url: string, kind: string): Promise<HomeworkSitePage> { return this.reader(url,kind); }
  choose(title: string, items: HomeworkSiteItem[]): Promise<HomeworkSiteItem | undefined> { return this.picker(title,items); }
  progress(text: string): void { this.reporter(text); }
}

export class ChaoxingHomeworkService implements NativeAgentPorts {

  private cancelled: boolean = false;
  private account: string = '';
  private runId: string = '';
  private schedule: CourseSchedule | undefined = undefined;
  private courses: HomeworkSiteItem[] = [];
  private batches: Map<string, HomeworkBatch> = new Map<string, HomeworkBatch>();
  private phase: string = '课程关联';
  private repository: StudyRepository;
  private site: HomeworkSitePort;
  private model: AgentModelBridge | undefined;
  private local: HomeworkSiteItem[] = [];
  private canUseTool: (name: string) => boolean;
  constructor(repository: StudyRepository, site: HomeworkSitePort, model?: AgentModelBridge,
    canUseTool: (name: string) => boolean = (): boolean => true) {
    this.repository = repository; this.site = site; this.model=model; this.canUseTool=canUseTool;
  }
  cancel(): void { this.cancelled = true;this.model?.cancel(); }
  isCancelled(): boolean { return this.cancelled || !this.canUseTool('open_homework_sync'); }
  complete(messages: string, tools: string): Promise<string> {
    if (this.isCancelled()) return Promise.reject(new Error('同步作业权限已关闭'));
    const definitions: AIToolDefinition[] = JSON.parse(tools) as AIToolDefinition[];
    tools = JSON.stringify(definitions.filter((tool: AIToolDefinition): boolean =>
      tool.function.name !== 'query_homework' || this.canUseTool('query_homework')));
    this.site.progress('学伴正在决定下一步…');
    return this.model ? this.model.complete(messages,tools) : Promise.reject(new Error('Model not configured'));
  }
  async run(userText: string = '',goalId: string = ''): Promise<HomeworkRunResult> {
    if (this.isCancelled()) throw new Error('请在设置 → AI 工具权限中开启同步学习通作业');
    this.schedule = await this.repository.readSchedule();
    if (this.schedule === undefined) throw new Error('请先导入本学期课表。');
    this.runId = 'homework-' + Date.now().toString() + '-' + Math.floor(Math.random()*1000000000).toString();
    this.site.progress('正在读取学习通课程…');
    const space: HomeworkSitePage = await this.site.read('https://i.mooc.chaoxing.com','space');
    if (!homeworkSiteUrl(space.next)) throw new Error('未找到课程列表，请先完成学习通登录。');
    const listing: HomeworkSitePage = await this.site.read(space.next,'courses');
    if (!/^\d+$/.test(listing.account)) throw new Error('无法确认当前账号，未执行同步。');
    this.account = listing.account;
    this.courses = listing.items;
    const local: HomeworkSiteItem[] = [];
    for (const entry of this.schedule.entries) {
      if (!local.some(item => item.title === entry.title)) local.push({title:entry.title,url:'',status:'',key:''});
    }
    this.local=local;
    const graph: NativeAgentGraph = await loadAgentGraph();
    if (userText) {
      if (!this.model) throw new Error('请先配置支持工具调用的模型');
      const raw: string = await this.repository.readHomeworkAgentState(this.account,this.schedule.importId);
      let checkpoint: string = '';
      if (raw) {
        const saved: HomeworkCheckpoint = JSON.parse(raw) as HomeworkCheckpoint;
        if (!saved.finished && (saved.goalId===goalId || /继续|重试|失败.*再|再.*失败/.test(userText))) checkpoint=raw;
      }
      return JSON.parse(await graph.runHomeworkAgent(JSON.stringify({runId:this.runId,userText:userText,goalId:goalId,
        persist:true,checkpoint:checkpoint}),this)) as HomeworkRunResult;
    }
    return JSON.parse(await graph.runHomeworkGraph(JSON.stringify({runId:this.runId,courses:local}),this)) as HomeworkRunResult;
  }
  async execute(name: string, args: string, callId: string): Promise<string> {
    if ((name !== 'agent_checkpoint' && this.isCancelled()) || callId !== this.runId || this.schedule === undefined) throw new Error('Stale sync or permission revoked');
    try {
    if (name === 'agent_checkpoint') {
      await this.repository.saveHomeworkAgentState(this.account,this.schedule.importId,args);
      return '{"status":"ok"}';
    }
    if (name === 'read_current_courses') return JSON.stringify({status:'ok',courses:this.local.map(item => item.title),term:this.schedule.academicTerm});
    if (name === 'query_homework') {
      if (!this.canUseTool('query_homework')) throw new Error('作业查询权限已关闭');
      const query: HomeworkQuery = JSON.parse(args) as HomeworkQuery;
      const tasks: DemoTask[] = (await this.repository.listTasks()).filter(item => (!query.course || item.course===query.course) &&
        (query.status==='all' || (item.status || (item.done ? 'completed' : 'pending'))===query.status));
      return JSON.stringify({status:'ok',tasks:tasks.slice(0,50).map((item: DemoTask): HomeworkView => ({title:item.title,course:item.course,status:item.status,
        published:item.published,deadline:item.deadline,score:item.score})),total:tasks.length});
    }
    if (name === 'sync_course') {
      const query: HomeworkQuery = JSON.parse(args) as HomeworkQuery;
      const local: HomeworkSiteItem | undefined = this.local.find(item => item.title===query.course);
      if (!local) throw new Error('Outside schedule');
      const read: HomeworkBatch = JSON.parse(await this.execute('read_course',JSON.stringify(local),callId)) as HomeworkBatch;
      if (read.status!=='ok') return JSON.stringify(read);
      return this.execute('save_course',JSON.stringify({course:local.title}),callId);
    }
    if (name === 'save_course') {
      this.phase = '账号核验';
      const submitted: HomeworkBatch = JSON.parse(args) as HomeworkBatch;
      const batch: HomeworkBatch | undefined = this.batches.get(submitted.course);
      if (batch === undefined) throw new Error('Missing batch');
      const space: HomeworkSitePage = await this.site.read('https://i.mooc.chaoxing.com','space');
      const current: HomeworkSitePage = await this.site.read(space.next,'courses');
      if (current.account !== this.account || this.isCancelled()) throw new Error('Account changed or permission revoked');
      this.phase = '本机保存';
      await this.repository.saveHomeworkCourse(this.account,this.schedule.academicTerm,batch.course,batch.key,
        this.schedule.importId,this.runId + ':' + batch.key,batch.tasks);
      this.batches.delete(batch.course);
      return JSON.stringify({status:'ok',message:batch.tasks.length.toString()+' 项作业已同步'});
    }
    if (name !== 'read_course') throw new Error('Unknown site tool');
    const local: HomeworkSiteItem = JSON.parse(args) as HomeworkSiteItem;
    this.phase = '课程关联';
    this.site.progress('正在同步 · ' + local.title);
    const binding: string = await this.repository.readHomeworkBinding(this.account,this.schedule.academicTerm,local.title);
    let selected: HomeworkSiteItem | undefined = this.courses.find(item => item.key === binding);
    let verifyTerm: boolean = false;
    if (selected === undefined) {
      const exact: HomeworkSiteItem[] = this.courses.filter(item => item.title === local.title);
      if (exact.length === 1) { selected = exact[0]; verifyTerm = true; }
      else {
        const alternatives: HomeworkSiteItem[] = exact.length ? exact : this.courses.filter(item => item.title.includes(local.title) || local.title.includes(item.title));
        if (!alternatives.length) return JSON.stringify({status:'error',message:'学习通未找到对应课程，未读取其他历史课程。'});
        selected = await this.site.choose(local.title,alternatives);
      }
    }
    if (selected === undefined) return JSON.stringify({status:'error',message:'未绑定对应课程，保留原数据。'});
    this.phase = '课程作业入口';
    const coursePage: HomeworkSitePage = await this.site.read(selected.url,'course');
    if (!homeworkSiteUrl(coursePage.next)) throw new Error('Missing homework entry');
    let url: string = coursePage.next;
    const items: HomeworkSiteItem[] = [];
    const visited: string[] = [];
    let expected: number = -1;
    for (let page: number = 0; page < 30; page++) {
      this.phase = '作业列表';
      if (visited.includes(url)) throw new Error('Repeated page');
      visited.push(url);
      const list: HomeworkSitePage = await this.site.read(url,'works');
      const remoteTerm: RegExpMatchArray | null = list.term.match(/\((\d{4})-\d{4}-([12])\)/);
      const localTerm: RegExpMatchArray | null = this.schedule.academicTerm.match(/(\d{4})\s*\/\s*([12])/);
      if (remoteTerm !== null && localTerm !== null && (remoteTerm[1] !== localTerm[1] || remoteTerm[2] !== localTerm[2])) throw new Error('Academic term mismatch');
      if (verifyTerm) {
        verifyTerm = false;
        if (remoteTerm === null || localTerm === null) {
          selected.description = list.term || selected.description;
          const confirmed: HomeworkSiteItem | undefined = await this.site.choose(local.title,[selected]);
          if (confirmed === undefined) return JSON.stringify({status:'error',message:'学期归属未确认，保留原数据。'});
        }
      }
      if (expected < 0) expected = list.total;
      for (const item of list.items) {
        if (!/^\d+$/.test(item.key) || items.some(prior => prior.key === item.key)) throw new Error('Invalid source');
        items.push(item);
      }
      if (!list.next) break;
      url = list.next;
    }
    this.phase = '列表完整性校验';
    if (expected < 0 || expected !== items.length) throw new Error('Incomplete homework pages');

    const tasks: DemoTask[] = [];
    for (const item of items) {
      this.phase = '作业状态识别';
      let status: string = '';
      try { status = homeworkStatus(item.status); }
      catch { return JSON.stringify({status:'error',message:'尚未识别平台状态“'+item.status.slice(0,40)+'”，原数据保留。'}); }
      this.phase = '作业详情';
      const detail: HomeworkSitePage = await this.site.read(item.url,'detail');
      const scoreText: string = detail.score.replace(/\s*(分|points?|pts?)\s*$/i,'').trim();
      const score: number | undefined = status === 'completed' && /^\d+(?:\.\d+)?$/.test(scoreText) ? Number(scoreText) : undefined;
      this.phase = '总分校验';
      if (status === 'completed' && score === undefined) return JSON.stringify({status:'error',message:'总分未能识别（平台原文：'+(detail.score.slice(0,30)||'未读取到')+'），原数据保留。'});
      tasks.push({id:'cx:'+this.account+':'+selected.key+':'+item.key,title:item.title,course:local.title,
        deadline:detail.deadline || '未读取到截止时间',published:detail.published,status:status,
        done:status==='completed',score:score,source:this.account+':'+selected.key,lastSyncedAt:Date.now()});
    }
    const batch: HomeworkBatch = {status:'ok',course:local.title,key:selected.key,tasks:tasks,message:''};
    this.batches.set(local.title,batch);

    return JSON.stringify(batch);
    } catch (error) {
      const code: string = error instanceof HomeworkSiteError ? error.code : 'read_failed';
      return JSON.stringify({status:'error',errorCode:code,message:code==='login' ? '学习通登录已失效，请登录后继续。' : this.phase + '未完成，原数据保留。'});
    }
  }
}
interface HomeworkQuery { course: string; status?: string; }
interface HomeworkView { title: string; course: string; status?: string; published?: string; deadline: string; score?: number; }
