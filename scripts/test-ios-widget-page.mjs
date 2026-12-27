import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import { api } from './course-agent-test-api.mjs';

const page=readFileSync(new URL('../entry/src/main/ets/pages/Index.ets',import.meta.url),'utf8');
const part=(start,end)=>page.slice(page.indexOf('  '+start),page.indexOf('  '+end,page.indexOf('  '+start)));
const source=stripTypeScriptTypes('class Page {\n'+part('private openWidgetSchedule(', 'dailyCourses(')+
  part('switchTab(tab:', 'private updateCourseClock(')+'}');
function fixture(platform='ios',now=Date.parse('2026-09-13T15:59:59Z')) {
  let next=false,retry;
  const Page=Function('currentPlatform','AppStorage','TaskActions','courseScheduleFocus','speechConfigStore',
    'cancelActiveSpeech','pauseVisibleVoiceChat','Edge','setTimeout','clearTimeout','Date',source+';return Page')(
    ()=>platform,{get:()=>next},{closeCompletion:p=>{p.completionStage='';p.completionScore='';}},
    api.courseScheduleFocus,{isSaving:()=>false},
    ()=>{},()=>{}, {Top:0},fn=>{retry=fn;},()=>{},{now:()=>now});
  const p=Object.assign(new Page(),{alive:true,storageReady:true,selectedTab:1,scheduleWeek:9,
    rootBack:{reset(){}},scheduleScroller:{scrollEdge(){}},inputController:{stopEditing(){}},
    sheet:'',completionStage:'',courseStartDate:'2026-09-01',focusScheduleToday(){
      const focus=api.courseScheduleFocus(this.courseStartDate,now);
      this.todayDate=focus.date;this.scheduleWeek=focus.week;this.selectedDay=focus.day;
    },
    closeKeySheet(){this.keyDraft='';this.fetchingModels=false;},
    async closeCourseImport(){this.courseImporting=false;},
    async closeHomework(){this.homeworkSyncRequested=false;this.thinking=false;},
    click(value=false){next=value;this.scheduleWidgetRequested=true;this.openWidgetSchedule();},retry(){retry();}});
  return p;
}
test('same-tab iOS tap resets browsed week and dismisses stale dialogs',()=>{
  const p=fixture();
  Object.assign(p,{deletionKind:'task',deletionId:'a',completionStage:'grade',completionScore:''});
  p.click();
  assert.deepEqual([p.scheduleWeek,p.deletionKind,p.deletionId,p.completionStage],[2,'','','']);
  p.click(true);assert.equal(p.scheduleWeek,3);
});
test('next week crosses Shanghai midnight and term start without changing today',()=>{
  const p=fixture();p.courseStartDate='2026-09-14';p.click(true);
  assert.deepEqual([p.todayDate,p.scheduleWeek,p.selectedDay],['2026-09-13',1,6]);
  const monday=fixture('ios',Date.parse('2026-09-13T16:00:00Z'));monday.click(true);
  assert.deepEqual([monday.todayDate,monday.scheduleWeek,monday.selectedDay],['2026-09-14',4,0]);
});
test('deferred opens keep the latest week through cold start and writes',()=>{
  const p=fixture();p.storageReady=false;p.click(true);assert.equal(p.scheduleWeek,9);
  p.storageReady=true;p.dataBusy=true;p.resumeIOSWidget();p.click();
  assert.equal(p.scheduleWeek,9);p.dataBusy=false;p.retry();assert.equal(p.scheduleWeek,2);
  p.savingKey=true;p.click(true);assert.equal(p.scheduleWeek,2);
  p.savingKey=false;p.retry();assert.equal(p.scheduleWeek,3);
});
test('preserve edits on cancel and use existing cleanup on confirmed departure',()=>{
  for(const state of [{sheet:'ai-key',keyDraft:'secret',fetchingModels:true},{knowledgeOpen:true,knowledgeCitation:{}},
    {courseImporting:true},{homeworkSyncRequested:true,thinking:true},{wrongQuestionSubpage:true},{sheet:'course-time'},{sheet:'task'}]){
    const p=Object.assign(fixture(),{selectedTab:state.wrongQuestionSubpage?4:3},state);p.click();
    assert.equal(p.confirmWidgetExit,true);p.cancelIOSWidget();
    for(const key in state)assert.deepEqual(p[key],state[key]);
    p.click();p.resumeIOSWidget(true);
    assert.equal(p.selectedTab,1);assert.equal(p.sheet,'');
    if(state.wrongQuestionSubpage){
      assert.match(page,/this.selectedTab === 4 \|\| !this.wrongQuestionSubpage/);
      const screen=readFileSync(new URL('../entry/src/main/ets/screens/WrongQuestionsScreen.ets',import.meta.url),'utf8');
      const disappear=screen.match(/aboutToDisappear\(\): void \{([^}]*)\}/)[1];
      Function(disappear).call({onBindBack(){},onSubpage:value=>{p.wrongQuestionSubpage=value;}});
    }
    for(const key of ['keyDraft','fetchingModels','knowledgeOpen','knowledgeCitation','courseImporting','homeworkSyncRequested','thinking','wrongQuestionSubpage'])assert.ok(!p[key],key);
  }
});
test('Android and Harmony taps retain their current navigation behavior',()=>{
  for(const platform of ['android','harmony']){
    const p=fixture(platform);p.sheet='settings';p.click();assert.equal(p.sheet,'');assert.equal(p.scheduleWeek,9);
  }
});
