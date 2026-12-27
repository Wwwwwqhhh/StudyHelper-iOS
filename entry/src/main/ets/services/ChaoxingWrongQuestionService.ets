import { HomeworkSitePage, HomeworkSiteItem, HomeworkSiteError, homeworkSiteUrl, homeworkRemoteId, homeworkStatus } from './ChaoxingHomeworkService';
import { WrongQuestionStore } from './WrongQuestionStore';
import { ChaoxingWrongImportScope } from '../models/WrongQuestionModels';
import { WrongQuestionInput, WrongQuestionContent, WrongQuestion, ChaoxingWrongSiteQuestion, ChaoxingWrongSitePage, ChaoxingWrongImportResult } from '../models/WrongQuestionModels';

export function chaoxingWrongImageUrl(url: string): boolean {
  return /^https:\/\/(?:(?:[a-z0-9-]+\.)*chaoxing\.com|p\.cldisk\.com)(?::443)?\//i.test(url);
}
export async function importChaoxingWrongQuestions(store: WrongQuestionStore,page: ChaoxingWrongSitePage,courseName: string,
  download: (url: string) => Promise<string>,remove: (path: string) => Promise<void>): Promise<ChaoxingWrongImportResult> {
  if(!/^https:\/\/([a-z0-9-]+\.)*chaoxing\.com(?::443)?\//i.test(page.url))throw new Error('请在学习通已批改作业页面读取');
  if(!page.graded)throw new Error('未识别到已批改作业，请先打开有逐题批改结果的页面');
  if(page.issues.length)throw new Error(page.issues.join('；'));
  if(!page.account||!page.course||!page.clazz||!page.work)throw new Error('当前页缺少账号、课程、班级或作业标识，请从课程入口重新进入该作业');
  if(!page.questions.length)throw new Error('当前页面没有可确认做错的题目，未创建错题夹');
  if(!courseName.trim())throw new Error('请填写学习通课程名称');
  const courseKey: string='cx:'+page.account+':'+page.course+':'+page.clazz;
  const inputs: WrongQuestionInput[]=[];const owned: string[]=[];const seen: string[]=[];
  try{
    for(const q of page.questions){
      if(!q.key)throw new Error('错题缺少稳定题目标识，未导入');
      const key: string=courseKey+':'+page.work+':'+q.key;if(seen.includes(key))continue;seen.push(key);if(await store.hasSource(key))continue;
      const images: string[]=[];
      for(const url of q.content.images){if(!chaoxingWrongImageUrl(url))throw new Error('题目图片来自未支持的地址，未导入');
        const path: string=await download(url);owned.push(path);images.push(path);}
      inputs.push({title:q.title,content:{text:q.content.text,images},answer:q.answer,notes:q.notes,sourceKey:key});
    }
    await store.prepareAnswers(inputs);
    const result: ChaoxingWrongImportResult=await store.importChaoxingQuestions(courseName,courseKey,inputs);

    const unused: string[]=[];
    for(const input of inputs)if(!result.sourceKeys.includes(input.sourceKey as string))unused.push(...input.content.images);
    if(unused.length){await store.queueCleanup(unused);for(const path of unused){try{await remove(path);await store.ackCleanup(path);}catch{}}}
    return result;
  }catch(error){
    await store.queueCleanup(owned);
    for(const path of owned){try{await remove(path);await store.ackCleanup(path);}catch{}}
    throw error as Error;
  }
}


export const CHAOXING_WRONG_PAGE_SCRIPT: string = `(function(){
var out={url:location.href,kind:'wrong',account:'',course:'',clazz:'',work:'',graded:false,complete:false,next:'',total:0,count:0,questions:[],issues:[]};
function text(n){return n?(n.innerText||n.textContent||'').trim():'';}
function param(doc,names){for(var k=0;k<names.length;k++){var value='';try{value=new URL(doc.location.href).searchParams.get(names[k])||'';}catch(e){}
if(!value){var el=doc.querySelector('input[name="'+names[k]+'"],input[id="'+names[k]+'"]');value=el?el.value:'';}
if(/^[0-9]+$/.test(value))return value;}return '';}
function images(node,doc){var list=[];if(!node)return list;node.querySelectorAll('img').forEach(function(image){var u=image.getAttribute('data-src')||image.getAttribute('src')||'';try{u=new URL(u,doc.location.href).href;}catch(e){u='';}if(u)list.push(u);});return Array.from(new Set(list));}
function numericScore(value){var s=value===null||value===undefined?'':String(value).trim();return /^(?:\\d+(?:\\.\\d+)?|\\.\\d+)(?:\\s*分)?$/.test(s)?Number(s.replace(/\\s*分$/,'')):null;}
function questionScores(node){
function attribute(names){for(var j=0;j<names.length;j++){var el=node.hasAttribute(names[j])?node:node.querySelector('['+names[j]+']');if(el)return numericScore(el.getAttribute(names[j]));}return null;}
function hidden(names){for(var j=0;j<names.length;j++){var el=node.querySelector('input[name="'+names[j]+'"]');if(el)return numericScore(el.value);}return null;}
var earned=attribute(['data-student-score','data-earned-score','data-score']);
var full=attribute(['data-full-score','data-max-score','data-total-score']);
if(earned===null)earned=hidden(['stuScore','studentScore','score']);
if(full===null)full=hidden(['fullScore','maxScore','totalScore','questionScore']);
var parts=node.querySelectorAll('.mark_score,.score,.question-score,.student-score,.stuScore');
for(var j=0;j<parts.length;j++){
var s=text(parts[j]);var pair=s.match(/^(?:(?:得分|本题得分)\\s*[:：]?\\s*)?(\\d+(?:\\.\\d+)?)\\s*分?\\s*[/／]\\s*(\\d+(?:\\.\\d+)?)\\s*分?$/);
if(pair){if(earned===null)earned=Number(pair[1]);if(full===null)full=Number(pair[2]);continue;}
var got=s.match(/(?:本题得分|我的得分|学生得分|得分)\\s*[:：]?\\s*(\\d+(?:\\.\\d+)?)\\s*分?/);
var max=s.match(/(?:本题满分|本题分值|满分|分值)\\s*[:：]?\\s*(\\d+(?:\\.\\d+)?)\\s*分?/);
if(earned===null)earned=got?Number(got[1]):numericScore(s);
if(full===null&&max)full=Number(max[1]);
}
if(full===null){var el=node.querySelector('.full-score,.max-score,.question-full-score');if(el)full=numericScore(text(el).replace(/^(?:满分|分值)\\s*[:：]?\\s*/,''));}
// 题干只读取明确的括号分值，不从题目、答案中的普通数字或作业总分推算。
if(full===null){var title=node.querySelector('.Zy_TItle,.mark_name,.question-stem,[data-question-content]');
var match=text(title).match(/[（(]\\s*(?:(?:单选题|多选题|判断题|填空题|简答题|计算题|论述题|解答题|综合题)[，,、\\s]*)?(?:本题(?:共)?|共)?\\s*(\\d+(?:\\.\\d+)?)\\s*分\\s*[）)]/);if(match)full=Number(match[1]);}
return {earned:earned,full:full};
}
function platformWrong(node){
var wrong=!!node.querySelector('.marking_cuo,.icon-cuo,.wrongIcon,.answerWrong,.icon-wrong,[data-correct="false"]');
var right=!!node.querySelector('.marking_dui,.icon-dui,.rightIcon,.answerRight,.icon-right,[data-correct="true"]');
var result=text(node.querySelector('.mark_result,.answer-result')).trim();
wrong=wrong||/^(回答错误|回答不正确|答案错误|错误)$/.test(result);right=right||/^(回答正确|答案正确|正确)$/.test(result);
if(wrong||right)return wrong===right?null:wrong;
// 没有平台批改标记时，只比较答案确定的客观题；简答、计算及图形题不能靠字符串判分。
var mine=node.querySelector('.stuAnswerContent,.my-answer,.student-answer,[data-student-answer]');
var correct=node.querySelector('.rightAnswerContent,.correct-answer,[data-correct-answer]');
if(!mine||!correct||mine.querySelector('img')||correct.querySelector('img'))return null;
var a=text(mine).trim(),b=text(correct).trim();if(!a||!b)return null;
var meta=text(node.querySelector('.mark_name .colorShallow'));
if(!meta){var m=text(node.querySelector('.mark_name,.Zy_TItle,.question-stem,[data-question-content]')).match(/[（(]([^）)]*)[）)]/);meta=m?m[1]:'';}
if(/单选题|单项选择题|多选题|多项选择题/.test(meta)){
function letters(s){var v=s.replace(/[\\s,，、;；|/]+/g,'').toUpperCase();return /^[A-H]+$/.test(v)?Array.from(new Set(v.split(''))).sort().join(''):null;}
var x=letters(a),y=letters(b);if(x===null||y===null)return null;
if(/单选题|单项选择题/.test(meta)&&(x.length!==1||y.length!==1))return null;
return x!==y;
}
if(/判断题/.test(meta)){
function judgement(s){var v=s.replace(/[\\s。.!！]/g,'');if(/^(对|正确|是|√|✓|true|t|yes)$/i.test(v))return true;if(/^(错|错误|不正确|否|×|✕|✖|false|f|no)$/i.test(v))return false;return null;}
var x=judgement(a),y=judgement(b);return x===null||y===null?null:x!==y;
}
return null;
}
function section(node,start,end){if(!node)return {text:'',images:[]};var copy=node.cloneNode(true);copy.querySelectorAll('br').forEach(function(br){br.replaceWith('\\n');});var body=copy.textContent||'';var match=body.match(new RegExp('(?:'+start+')[：:]\\\\s*([\\\\s\\\\S]*?)(?:(?:'+end+')[：:]|$)'));
var result={text:match?match[1].trim():'',images:[]};var active=false;function visit(n){if(n.nodeType===3){var t=n.textContent||'';if(new RegExp('(?:'+start+')[：:]').test(t))active=true;if(new RegExp('(?:'+end+')[：:]').test(t))active=false;}else if(n.nodeType===1){if(n.tagName==='IMG'&&active){var src=n.getAttribute('data-src')||n.getAttribute('src')||'';if(src){try{result.images.push(new URL(src,location.href).href);}catch(e){}}}Array.from(n.childNodes).forEach(visit);}}visit(node);return result;}
var docs=[document];for(var i=0;i<docs.length&&i<8;i++){try{var frames=docs[i].querySelectorAll('iframe');for(var j=0;j<frames.length;j++){try{var d=frames[j].contentDocument;if(d&&docs.indexOf(d)<0)docs.push(d);}catch(e){}}}catch(e){}}
for(var i=0;i<docs.length;i++){if(docs[i].querySelector('input[type="password"]')){out.kind='login';return JSON.stringify(out);}}
var questionSelector='.questionLi,.TiMu,.question-item,[data-question-id]';
var chosen;for(var i=0;i<docs.length;i++){
var title=docs[i].querySelector('.mark_title');
// 与作业详情读取一致：分数可能是标题的同级元素，而不是标题内部的元素。
var score=title&&title.parentElement?title.parentElement.querySelector('.resultNum'):null;
if(docs[i].querySelector(questionSelector)&&(score||docs[i].querySelector('.graded-result,[data-graded="true"]'))){chosen=docs[i];break;}}
if(!chosen)return JSON.stringify(out);out.url=chosen.location.href;out.graded=true;
for(var i=0;i<docs.length;i++){out.account=out.account||param(docs[i],['userId','userid','uid','cpi']);out.course=out.course||param(docs[i],['courseId','courseid']);out.clazz=out.clazz||param(docs[i],['clazzId','clazzid','classId']);out.work=out.work||param(docs[i],['workId','workid']);}
// 泛雅的整个作业也带TiMu类；只采集内部真正的题目叶节点，不能把作业容器当一道题。
var nodes=Array.from(chosen.querySelectorAll(questionSelector)).filter(function(n){return !n.querySelector(questionSelector);});
if(nodes.length>100){out.issues.push('当前页超过100题，暂不支持该页面');return JSON.stringify(out);}out.count=nodes.length;out.total=-1;
var declared=chosen.querySelector('[data-question-total],input[name="questionTotal"]');if(declared){var value=declared.getAttribute('data-question-total')||declared.value;if(/^\\d+$/.test(value))out.total=Number(value);}
var next=Array.from(chosen.querySelectorAll('a')).find(function(a){return /^(下一页|下页|>)$/.test(text(a))&&!/disabled/.test(a.className);});if(next){try{out.next=new URL(next.getAttribute('href')||'',chosen.location.href).href;}catch(e){out.issues.push('题目下一页入口无效');}}
var keys=[];
for(var i=0;i<nodes.length;i++){var n=nodes[i];
var scores=questionScores(n);
var wrong=null;
if(scores.earned!==null&&scores.full!==null){
if(scores.full<=0||scores.earned<0||scores.earned>scores.full){out.issues.push('第'+(i+1)+'题的逐题得分或满分无效');continue;}
wrong=scores.earned<scores.full;
}else if(scores.full===null&&!/待批阅|待批改|未批阅|未批改|待评分/.test(text(n.querySelector('.mark_score,.score,.question-score'))))wrong=platformWrong(n);
if(wrong===null){out.issues.push('第'+(i+1)+'题缺少可比较的逐题得分或满分，且没有可确认的批改结果');continue;}
if(!wrong)continue;
var key=n.getAttribute('data-question-id')||n.getAttribute('data-id')||'';var hidden=n.querySelector('input[name="questionId"],input[name="questionid"]');if(!key&&hidden)key=hidden.value;
if(!key&&/^\\d+$/.test(n.getAttribute('data')||''))key=n.getAttribute('data');
if(!key){var nativeId=(n.id||'').match(/^question(\\d+)$/);if(nativeId)key=nativeId[1];}
if(!key||keys.indexOf(key)>=0){out.issues.push('第'+(i+1)+'题缺少或重复题目标识');continue;}keys.push(key);
var stem=n.querySelector('.Zy_TItle,.mark_name,.question-stem,[data-question-content]');if(!stem){out.issues.push('第'+(i+1)+'题没有可读取题干');continue;}
var clone=stem.cloneNode(true);clone.querySelectorAll('script,style,input,button').forEach(function(x){x.remove();});var body=text(clone);var options=n.querySelector('.Zy_ulTop,.mark_letter,.question-options');if(options)body+='\\n'+text(options);
if(/[\\uE000-\\uF8FF]/.test(body)||n.querySelector('.font-cxsecret')){out.issues.push('第'+(i+1)+'题使用加密字体，暂不支持');continue;}
var pics=Array.from(new Set(images(stem,chosen).concat(images(options,chosen))));if(!body.trim()&&!pics.length){out.issues.push('第'+(i+1)+'题题干为空');continue;}
var block=n.querySelector('.mark_answer,.answer-analysis');var correctNode=n.querySelector('.rightAnswerContent,.correct-answer,[data-correct-answer]');var mineNode=n.querySelector('.stuAnswerContent,.my-answer,.student-answer,[data-student-answer]');var teacherNode=n.querySelector('.teacher-comment,.teacher-feedback,.mark_comment,[data-teacher-comment]');
var correct=correctNode?{text:text(correctNode),images:images(correctNode,chosen)}:section(block,'正确答案|参考答案','我的答案|学生答案|教师批语|答案解析');
var mine=mineNode?{text:text(mineNode),images:images(mineNode,chosen)}:section(block,'我的答案|学生答案','正确答案|参考答案|教师批语|答案解析');
var teacher=teacherNode?{text:text(teacherNode),images:images(teacherNode,chosen)}:section(block,'教师批语|教师评语','正确答案|参考答案|我的答案|学生答案');
var answer=correct.text;if(teacher.text)answer=(answer?'参考答案：'+answer+'\\n':'')+'教师批语：'+teacher.text;
var number=Number(n.getAttribute('data-question-number'))||i+1;var stemNumber=body.match(/^\\s*(\\d+)[.、．]/);if(stemNumber)number=Number(stemNumber[1]);
out.questions.push({key:key,number:number,title:body.trim().split('\\n')[0].slice(0,60)||'图片错题',content:{text:body.trim(),images:pics},answer:answer,answerImages:Array.from(new Set(correct.images.concat(teacher.images))),initialAnswer:mine,notes:'来源：学习通已批改作业'});
}
out.complete=out.issues.length===0;return JSON.stringify(out);})()`;

export interface ChaoxingWrongDetailPage extends ChaoxingWrongSitePage { complete?: boolean; next?: string; total?: number; count?: number; }
export interface ChaoxingWrongSitePort {
  read(url: string, kind: string): Promise<HomeworkSitePage>;
  readWrong(url: string): Promise<ChaoxingWrongDetailPage>;
  progress(message: string): void;
}
export class CallbackChaoxingWrongSitePort implements ChaoxingWrongSitePort {
  private reader: (url: string,kind: string) => Promise<HomeworkSitePage>;
  private wrongReader: (url: string) => Promise<ChaoxingWrongDetailPage>;
  private reporter: (message: string) => void;
  constructor(reader: (url: string,kind: string) => Promise<HomeworkSitePage>,wrongReader: (url: string) => Promise<ChaoxingWrongDetailPage>,reporter: (message: string) => void){this.reader=reader;this.wrongReader=wrongReader;this.reporter=reporter;}
  read(url: string,kind: string): Promise<HomeworkSitePage>{return this.reader(url,kind);}
  readWrong(url: string): Promise<ChaoxingWrongDetailPage>{return this.wrongReader(url);}
  progress(message: string): void{this.reporter(message);}
}
export interface ChaoxingWrongCourses { account: string; courses: HomeworkSiteItem[]; selected: string[]; }
export interface ChaoxingWrongBatchResult { imported: number; skipped: number; failed: number; pendingTitles: number; cancelled: boolean; needsLogin: boolean; messages: string[]; }
export interface ChaoxingTitleRetryResult { updated: number; pending: number; }
export function chaoxingWrongTermKey(value: string): string {
  const match: RegExpMatchArray|null=value.match(/(20\d{2})\s*(?:[-—/]\s*20\d{2}\s*[-—/]\s*|\/\s*)([12])(?:\D|$)/);
  if(match)return match[1]+'/'+match[2];
  const chinese: RegExpMatchArray|null=value.match(/(20\d{2})\s*[-—]\s*20\d{2}\s*学年\s*第?\s*([一二12])\s*学期/);
  return chinese?chinese[1]+'/'+(/[一1]/.test(chinese[2])?'1':'2'):'';
}
export class ChaoxingWrongQuestionService {
  private cancelled: boolean = false;
  private interrupt: (() => void)|undefined = undefined;
  private scope: ChaoxingWrongImportScope = {term:'',titles:[],bindings:[]};
  private store: WrongQuestionStore;
  private site: ChaoxingWrongSitePort;
  private download: (url: string) => Promise<string>;
  private remove: (path: string) => Promise<void>;
  private titles: (items: WrongQuestionInput[],isCancelled?: () => boolean) => Promise<WrongQuestionInput[]>;
  constructor(store: WrongQuestionStore, site: ChaoxingWrongSitePort, download: (url: string) => Promise<string>,
    remove: (path: string) => Promise<void>, titles: (items: WrongQuestionInput[],isCancelled?: () => boolean) => Promise<WrongQuestionInput[]>) {
    this.store=store;this.site=site;this.download=download;this.remove=remove;this.titles=titles;
  }
  cancel(): void { this.cancelled=true;this.interrupt?.(); }
  isCancelled(): boolean { return this.cancelled; }
  private check(): void { if(this.cancelled)throw new Error('采集已取消'); }
  private wait<T>(operation: Promise<T>,late?: (value: T) => Promise<void>): Promise<T> {
    return new Promise<T>((resolve: (value: T) => void,reject: (reason: Error) => void): void=>{
      let done: boolean=false;
      const stop: () => void=(): void=>{if(done)return;done=true;this.interrupt=undefined;reject(new Error('采集已取消'));};
      this.interrupt=stop;
      operation.then((value: T): void=>{
        if(done){if(late)late(value).catch(()=>{});return;}
        done=true;if(this.interrupt===stop)this.interrupt=undefined;resolve(value);
      },(error: Error): void=>{if(done)return;done=true;if(this.interrupt===stop)this.interrupt=undefined;reject(error);});
      if(this.cancelled)stop();
    });
  }
  private allowedCourse(course: HomeworkSiteItem): boolean {
    const name: string=course.title.replace(/\s+/g,'').toLowerCase();
    return this.scope.bindings.includes(course.key)||this.scope.titles.some((title: string): boolean=>title.replace(/\s+/g,'').toLowerCase()===name);
  }
  private async loadScope(account: string): Promise<void> {
    this.scope=await this.store.readImportScope(account);this.check();
    if(!chaoxingWrongTermKey(this.scope.term))throw new Error('本地课表学期格式无法核验，请补全学期后重试');
  }
  private async currentCourses(): Promise<HomeworkSitePage> {
    this.check();const space: HomeworkSitePage=await this.wait(this.site.read('https://i.mooc.chaoxing.com','space'));this.check();
    if(!homeworkSiteUrl(space.next))throw new Error('请先完成学习通登录');
    const listing: HomeworkSitePage=await this.wait(this.site.read(space.next,'courses'));this.check();
    if(!/^\d+$/.test(listing.account))throw new Error('无法核验当前学习通账号');
    return listing;
  }
  async loadCourses(): Promise<ChaoxingWrongCourses> {
    const listing: HomeworkSitePage=await this.currentCourses();
    await this.loadScope(listing.account);

    await this.store.saveSelectedCourses(listing.account,[]);
    const courses: HomeworkSiteItem[]=listing.items.filter((item: HomeworkSiteItem): boolean => /^\d+:\d+$/.test(item.key)&&homeworkSiteUrl(item.url)&&this.allowedCourse(item));
    return {account:listing.account,courses,selected:[]};
  }
  private async verifyAccount(account: string): Promise<void> {
    const current: HomeworkSitePage=await this.currentCourses();
    if(current.account!==account){this.cancel();throw new Error('学习通账号已变化，已停止采集，请重新选择课程');}
  }
  private async works(course: HomeworkSiteItem): Promise<HomeworkSiteItem[]> {
    this.check();const entry: HomeworkSitePage=await this.wait(this.site.read(course.url,'course'));this.check();
    let url: string=entry.next;const visited: string[]=[];const items: HomeworkSiteItem[]=[];let expected: number=-1;
    for(let index: number=0;index<30;index++){
      if(!homeworkSiteUrl(url)||visited.includes(url))throw new Error('作业分页入口无效或重复');visited.push(url);
      this.check();const page: HomeworkSitePage=await this.wait(this.site.read(url,'works'));this.check();
      const remoteTerm: string=chaoxingWrongTermKey(page.term||'');
      if(remoteTerm&&remoteTerm!==chaoxingWrongTermKey(this.scope.term))throw new Error('课程不属于本学期，已跳过');
      if(!remoteTerm&&!this.scope.bindings.includes(course.key))throw new Error('无法核验课程学期，未读取历史课程作业');
      if(expected<0)expected=page.total;
      if(page.total!==expected)throw new Error('作业列表在读取时变化，请重试');
      for(const item of page.items){
        const remoteId: string=homeworkRemoteId(item.url,'workId');
        if(!/^\d+$/.test(item.key)||remoteId!==item.key||!homeworkSiteUrl(item.url)||items.some((prior: HomeworkSiteItem): boolean=>prior.key===item.key))throw new Error('作业缺少有效的稳定 workId');
        items.push(item);
      }
      if(!page.next){if(expected<0||items.length!==expected)throw new Error('作业分页不完整，未读取详情');return items;}
      url=page.next;
    }
    throw new Error('作业分页超过读取上限');
  }
  private async clean(paths: string[]): Promise<void> {
    if(!paths.length)return;
    await this.store.queueCleanup(paths);
    await this.store.cleanImages(this.remove);
  }
  private async copyImages(urls: string[],owned: string[]): Promise<string[]> {
    const copied: string[]=[];
    for(const url of urls){this.check();if(!chaoxingWrongImageUrl(url))throw new Error('图片来自未支持的地址，未保存本份作业');const path: string=await this.wait(this.download(url),(late: string): Promise<void>=>this.clean([late]));owned.push(path);copied.push(path);this.check();}
    return copied;
  }
  private async withTitles(inputs: WrongQuestionInput[]): Promise<WrongQuestionInput[]> {
    if(!inputs.length)return inputs;
    try{
      this.check();const generated: WrongQuestionInput[]=await this.wait(this.titles(inputs,(): boolean=>this.cancelled));this.check();
      for(const input of inputs){
        const matches: WrongQuestionInput[]=generated.filter((item: WrongQuestionInput): boolean => item.sourceKey===input.sourceKey);
        if(matches.length===1&&matches[0].title.trim()&&matches[0].titlePending===false){input.title=matches[0].title.trim();input.titlePending=false;}
      }
    }catch{this.check();}
    return inputs;
  }
  private async readWork(account: string,course: HomeworkSiteItem,work: HomeworkSiteItem): Promise<WrongQuestionInput[]> {
    const courseKey: string='cx:'+account+':'+course.key;const workKey: string=courseKey+':'+work.key;
    const questions: ChaoxingWrongSiteQuestion[]=[];const pages: string[]=[];let url: string=work.url;let total: number=-1;let readCount: number=0;
    for(let index: number=0;index<30;index++){
      this.check();if(pages.includes(url)||!homeworkSiteUrl(url))throw new Error('题目分页无效或重复');pages.push(url);
      const page: ChaoxingWrongDetailPage=await this.wait(this.site.readWrong(url));this.check();
      if(!page.graded||!page.complete||page.issues.length)throw new Error(page.issues.join('；')||'逐题批改结果不完整，未标记已读取');
      const ids: string[]=course.key.split(':');
      if(page.account!==account){this.cancel();throw new Error('学习通账号已变化，已停止采集');}
      if(page.course!==ids[0]||page.clazz!==ids[1]||page.work!==work.key)throw new Error('作业或课程标识不匹配');
      for(const q of page.questions){if(!q.key||questions.some((prior: ChaoxingWrongSiteQuestion): boolean=>prior.key===q.key))throw new Error('题目标识缺失或重复');questions.push(q);}
      if(page.total!==undefined&&page.total>=0){if(total<0)total=page.total;else if(total!==page.total)throw new Error('题目分页数量不一致');}
      if(page.count!==undefined)readCount+=page.count;
      if(!page.next)break;
      if(index===29)throw new Error('题目分页超过上限');url=page.next;
    }
    if(total>=0&&readCount!==total)throw new Error('题目分页不完整，未保存本份作业');
    const inputs: WrongQuestionInput[]=[];const owned: string[]=[];let committed: boolean=false;
    try{
      await this.verifyAccount(account);
      for(let index: number=0;index<questions.length;index++){
        this.check();const q: ChaoxingWrongSiteQuestion=questions[index];const sourceKey: string=workKey+':'+q.key;
        if(await this.store.hasSource(sourceKey))continue;this.check();
        const images: string[]=await this.copyImages(q.content.images,owned);
        const answerImages: string[]=await this.copyImages(q.answerImages||[],owned);
        const initialAnswer: WrongQuestionContent|undefined=q.initialAnswer===undefined||(!q.initialAnswer.text.trim()&&!q.initialAnswer.images.length)?undefined:{text:q.initialAnswer.text,images:await this.copyImages(q.initialAnswer.images,owned)};
        inputs.push({title:course.title+' · '+work.title+' · 第'+(q.number||index+1).toString()+'题',content:{text:q.content.text,images},answer:q.answer,answerImages,notes:q.notes,
          sourceKey,sourceWork:workKey,initialAnswer,titlePending:true});
      }
      await this.withTitles(inputs);await this.wait(this.store.prepareAnswers(inputs,(): boolean=>this.cancelled));await this.verifyAccount(account);this.check();
      const result: ChaoxingWrongImportResult=await this.store.importChaoxingWork(course.title,courseKey,workKey,inputs,(): boolean=>this.cancelled);
      committed=true;
      const unused: string[]=[];
      for(const input of inputs)if(!result.sourceKeys.includes(input.sourceKey as string))unused.push(...input.content.images,...(input.answerImages||[]),...(input.initialAnswer?.images||[]));
      try{await this.wait(this.clean(unused));}catch{this.site.progress('作业已保存，部分临时图片稍后清理');}
      return inputs.filter((input: WrongQuestionInput): boolean=>result.sourceKeys.includes(input.sourceKey as string));
    }catch(error){
      if(!committed){
        if(this.cancelled)this.clean(owned).catch(()=>{this.site.progress('未使用的临时图片稍后清理');});
        else await this.clean(owned);
      }
      throw error as Error;
    }
  }
  async run(account: string,courses: HomeworkSiteItem[]): Promise<ChaoxingWrongBatchResult> {
    const result: ChaoxingWrongBatchResult={imported:0,skipped:0,failed:0,pendingTitles:0,cancelled:false,needsLogin:false,messages:[]};
    if(this.cancelled){result.cancelled=true;return result;}
    await this.loadScope(account);
    try{await this.verifyAccount(account);}catch(error){if(!this.cancelled)throw error as Error;result.cancelled=true;return result;}
    for(const course of courses){
      if(this.cancelled)break;
      try{
        if(!this.allowedCourse(course))throw new Error('不在本学期课表中，已跳过');
        const legacyAccount: string=homeworkRemoteId(course.url,'cpi');
        const courseKey: string='cx:'+account+':'+course.key;
        const legacyCourseKey: string='cx:'+legacyAccount+':'+course.key;
        if(legacyAccount&&legacyCourseKey!==courseKey){
          await this.store.adoptLegacyChaoxingCourse(courseKey,legacyCourseKey);this.check();
        }
        this.site.progress('正在读取课程 · '+course.title);const works: HomeworkSiteItem[]=await this.works(course);
        for(const work of works){
          this.check();const workKey: string='cx:'+account+':'+course.key+':'+work.key;
          if(await this.store.isWorkRead(workKey)){result.skipped++;continue;}

          let status: string='';
          try{status=homeworkStatus(work.status);}catch{result.skipped++;result.messages.push(course.title+' / '+work.title+'：未识别平台状态「'+work.status+'」，已跳过');continue;}
          if(status!=='completed'){result.skipped++;continue;}
          try{
            this.site.progress(course.title+' · '+work.title);const saved: WrongQuestionInput[]=await this.readWork(account,course,work);
            result.imported+=saved.length;result.pendingTitles+=saved.filter((input: WrongQuestionInput): boolean=>input.titlePending===true).length;
          }catch(error){
            if(this.cancelled)throw error as Error;
            result.failed++;result.messages.push(course.title+' / '+work.title+'：'+(error as Error).message);
            if(error instanceof HomeworkSiteError&&error.code==='login'){result.needsLogin=true;break;}
          }
        }
        if(result.needsLogin)break;
      }catch(error){
        if(!this.cancelled)result.failed++;result.messages.push(course.title+'：'+(error as Error).message);
        if(error instanceof HomeworkSiteError&&error.code==='login'){result.needsLogin=true;break;}
      }
    }
    result.cancelled=this.cancelled;
    if(!result.cancelled)await this.store.saveSelectedCourses(account,[]);
    return result;
  }
  async retryTitles(courseKey?: string): Promise<ChaoxingTitleRetryResult> {
    const pending: WrongQuestion[]=await this.store.listPendingTitles(courseKey);let updated: number=0;
    const inputs: WrongQuestionInput[]=pending.map((q: WrongQuestion): WrongQuestionInput=>({title:q.title,content:q.content,answer:q.answer,sourceKey:q.sourceKey,titlePending:true}));
    await this.withTitles(inputs);
    for(let index: number=0;index<inputs.length;index++){this.check();if(inputs[index].titlePending===false){await this.store.updateTitle(pending[index].id,inputs[index].title);updated++;}}
    return {updated,pending:pending.length-updated};
  }
}
