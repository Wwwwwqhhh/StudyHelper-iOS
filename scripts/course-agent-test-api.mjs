import { readFile } from 'node:fs/promises';
import { stripTypeScriptTypes } from 'node:module';

const paths = ['services/WrongQuestionAnalysisService.ets', 'services/ExistingConnectionWebSearch.ets', 'models/LearningNotebookModels.ets', 'agent/LearningNotebookTools.ets', 'models/TutoringModels.ets', 'agent/TutoringTools.ets', 'services/TutoringPrompt.ets', 'models/AIConfigModels.ets', 'models/AIChatModels.ets', 'models/StudyModels.ets',
  'models/StudyPersistenceModels.ets', 'models/WrongQuestionModels.ets', 'models/CourseImportModels.ets', 'models/CourseAgentModels.ets','models/KnowledgeModels.ets',
  'services/AIConfigParser.ets', 'services/ChatAttachment.ets', 'services/OpenAIChatService.ets', 'services/CourseImportGuidance.ets',
  'services/AIConversation.ets', 'services/KnowledgeVisuals.ets', 'services/VoiceReply.ets',
  'services/CourseTimetableService.ets', 'services/CourseScheduleDate.ets', 'services/CourseWeekGrid.ets', 'services/ScheduleWidgetData.ets',
  'services/CourseImportService.ets', 'services/CourseCandidateValidator.ets',
  'services/CourseRecognitionTools.ets', 'services/CourseRecognitionPrompt.ets', 'services/CourseAgentService.ets', 'services/CourseImportTaskService.ets', 'services/StudyDatabaseAccess.ets', 'services/CourseScheduleStore.ets', 'services/WrongQuestionStore.ets','services/StudyRepository.ets',
  'agent/AgentModels.ets', 'agent/AgentToolRegistry.ets', 'agent/StudyQueryTools.ets',
  'agent/AgentModelBridge.ets', 'agent/AgentRuntimeService.ets', 'services/KnowledgeCitations.ets', 'agent/KnowledgeTools.ets'];
const source = (await Promise.all(paths.map(async path =>
  (await readFile(new URL('../entry/src/main/ets/' + path, import.meta.url), 'utf8'))
    .replace(/^import[\s\S]*?from\s+['"][^'"]+['"];?\r?\n/gm, '').replace(/^export \{[^}]+\} from [^\n]+\n/gm, '')))).join('\n');
export const api = await import('data:text/javascript;base64,' +
  Buffer.from(`import { runGraph, runCourseGraph } from '${new URL('../tools/agent-runtime/src/graph.mjs', import.meta.url).href}';
const loadAgentGraph = async () => ({runGraph,runCourseGraph});
const getKnowledgeStore = () => undefined;\n` + stripTypeScriptTypes(source, { mode: 'transform' })).toString('base64'));

export function testConfig() {
  return { schemaVersion: 1, activeProfile: 'test', connectTimeoutMs: 1200, readTimeoutMs: 30000,
    profiles: [{ id: 'test', displayName: 'Anonymous model substitute', provider: 'custom',
      protocol: 'openai-chat-completions', baseUrl: 'https://fixture.invalid/v1', model: 'fixture-tools',
      credentialId: 'test-key', supportsAudioInput: false, supportsToolCalling: true }] };
}

export function call(name, args, id = 'call-1') {
  return { id, type: 'function', function: { name, arguments: JSON.stringify(args) } };
}
export function toolResponse(toolCall, finish = 'tool_calls') {
  return { statusCode: 200, body: JSON.stringify({ choices: [{ message: { role: 'assistant', content: null,
    tool_calls: [toolCall] }, finish_reason: finish }] }) };
}

export function scriptedModel(script) {
  const requests = [];
  const service = new api.OpenAIChatService({ async send(request) {
    requests.push(JSON.parse(request.body));
    const result = script(requests.at(-1), requests.length);
    return result;
  }, cancel() {} }, { getKey() { return 'anonymous-test-key'; } });
  return { service, requests };
}

export function sampleSnapshot() {
  const block = (id, kind, text, row, column) => ({ id, kind, text, row, column,
    rowSpan: 1, columnSpan: 1, x: column * 100, y: row * 60, width: 100, height: 60 });
  return { version: 1, requestId: 'read-test', origin: 'https://school.invalid', coverage: 'complete', issues: [],
    regions: [{ id: 'r0', kind: 'table', label: '匿名课表', blocks: [
      block('h-day', 'header', '星期三', 0, 1), block('h-section', 'header', '第1-2节', 1, 0),
      block('course-1', 'course', '线性代数 1-16周 教师：陈老师 教室：A101', 1, 1)
    ] }] };
}
export function sampleCandidate() {
  return { academicTerm: '2026 秋季', coverage: 'complete', accountedBlockIds: ['course-1'], entries: [{
    title: '线性代数', teacher: '陈老师', location: 'A101', weekday: '3', sections: '1-2', weeks: '1-16周',
    titleEvidence: ['course-1'], weekdayEvidence: ['h-day'], sectionsEvidence: ['h-section'], weeksEvidence: ['course-1']
  }] };
}
