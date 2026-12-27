import { HomeworkSitePage, HOMEWORK_PAGE_SCRIPT, HomeworkSiteError, homeworkSiteUrl } from './ChaoxingHomeworkService';

export const CHAOXING_LOGIN_URL: string = 'https://passport2.chaoxing.com/';
export const CHAOXING_SPACE_URL: string = 'https://i.mooc.chaoxing.com';

export const CHAOXING_SESSION_PAGE_SCRIPT: string = HOMEWORK_PAGE_SCRIPT.replace('return JSON.stringify(out);})()',
  `var uid=document.querySelector('input[name="uid"],input[id="uid"],input[name="userId"],input[id="userId"]');
var value=uid?uid.value:'';
if(!value&&typeof window!=='undefined'){if(typeof window.uid!=='undefined')value=String(window.uid);else if(typeof window._uid!=='undefined')value=String(window._uid);}
if(!value){var own=Array.from(document.querySelectorAll('a[href]')).find(function(a){return /[?&](?:uid|userId)=\\d+(?:&|$)/i.test(a.href)&&/个人|资料|设置|空间/.test(text(a));});if(own)value=param(own.href,'uid')||param(own.href,'userId');}
if((out.kind==='space'||out.kind==='courses')&&/^\\d+$/.test(value))out.account=value;
return JSON.stringify(out);})()`);

interface ChaoxingWrongSessionProbe extends HomeworkSitePage { graded?: boolean; issues?: string[]; }
export interface ChaoxingWebSessionOptions {
  load: (url: string) => void;
  evaluate: (script: string) => Promise<string>;
  loading: () => boolean;
  cancelled: () => boolean;
  connected: (value: boolean) => void;
}

export class ChaoxingWebSessionReader {
  private options: ChaoxingWebSessionOptions;
  private requests: number = 0;
  private beganAt: number = Date.now();
  private preferStableAccount: boolean;
  private preferredAccount: string = '';
  private account: string = '';
  private generation: number = 0;
  constructor(options: ChaoxingWebSessionOptions,preferStableAccount: boolean=false){this.options=options;this.preferStableAccount=preferStableAccount;}
  reset(): void {this.generation++;this.requests=0;this.beganAt=Date.now();}
  cancel(): void {this.generation++;}
  accountId(): string {return this.account;}
  extendBudget(duration: number): void {this.beganAt+=duration;}
  private allowedRoute(url: string,kind: string): boolean {
    if(!homeworkSiteUrl(url))return false;
    const route: string=url.split('?')[0];
    const paths: string[]=kind==='detail'||kind==='wrong' ? ['/work/task','/work/view','/work/dowork']:
      kind==='works'?['/work/list']:kind==='course'?['/visit/stucoursemiddle','/mycourse/stu']:
        kind==='courses'?['/visit/interaction']:['https://i.mooc.chaoxing.com'];
    return paths.some((path: string): boolean=>route.endsWith(path)||(kind==='space'&&route===path+'/'));
  }
  async raw(url: string,kind: string,script: string): Promise<string> {
    const generation: number=this.generation;
    if(!this.allowedRoute(url,kind))throw new Error('未开放的采集入口');
    if(++this.requests>256||Date.now()-this.beganAt>600000)throw new Error('读取达到上限，请缩小范围后重试。');
    if(this.options.cancelled())throw new Error('采集已取消');
    this.options.load(url);
    for(let attempt: number=0;attempt<100;attempt++){
      await new Promise<void>((resolve: () => void)=>setTimeout(resolve,300));
      if(generation!==this.generation||this.options.cancelled())throw new Error('采集已取消');
      if(this.options.loading())continue;
      const raw: string=await this.options.evaluate(script);
      if(generation!==this.generation||this.options.cancelled())throw new Error('采集已取消');
      let probe: HomeworkSitePage=JSON.parse(raw) as HomeworkSitePage;
      if(typeof probe==='string')probe=JSON.parse(probe as string) as HomeworkSitePage;
      if(probe.kind==='login'){this.options.connected(false);throw new HomeworkSiteError('login','登录或验证已失效，请在网页完成后继续');}
      if(kind==='wrong'){
        if((probe as ChaoxingWrongSessionProbe).graded||((probe as ChaoxingWrongSessionProbe).issues||[]).length)return JSON.stringify(probe);
        continue;
      }
      if(probe.kind===kind&&(!['course','space'].includes(kind)||homeworkSiteUrl(probe.next))){
        if(this.preferStableAccount&&kind==='space'){
          this.preferredAccount=/^\d+$/.test(probe.account)?probe.account:'';
        }
        if(kind==='courses'){
          if(this.preferStableAccount&&this.preferredAccount)probe.account=this.preferredAccount;
          this.account=probe.account||'';
        }
        if(kind==='courses'&&probe.account)this.options.connected(true);
        return JSON.stringify(probe);
      }
    }
    throw new HomeworkSiteError('timeout','页面未完整加载，请检查网络或登录状态');
  }
  async read(url: string,kind: string): Promise<HomeworkSitePage> {
    return JSON.parse(await this.raw(url,kind,this.preferStableAccount?CHAOXING_SESSION_PAGE_SCRIPT:HOMEWORK_PAGE_SCRIPT)) as HomeworkSitePage;
  }
}
