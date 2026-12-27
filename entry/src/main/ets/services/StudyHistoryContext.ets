import { DemoMessage } from '../models/StudyModels';
import { AIChatMessage } from '../models/AIChatModels';


export function createRestoredContext(messages: DemoMessage[]): AIChatMessage[] {
  let question: DemoMessage | undefined = undefined;
  let rounds: AIChatMessage[][] = [];
  for (const message of messages) {
    if (message.role === 'user') {
      question = message.status === 'answered' ? message : undefined;
    } else if (message.role === 'assistant' && message.status === 'complete' && question !== undefined) {
      const group: AIChatMessage[] = [{ role: 'user', content: question.text }];
      if (message.importCallId !== undefined && message.importActionState !== 'pending') {

        group.push({ role: 'assistant', content: '', tool_calls: [{ id: message.importCallId, type: 'function',
          function: { name: 'open_course_import', arguments: '{}' } }] });
        group.push({ role: 'tool', tool_call_id: message.importCallId,
          content: JSON.stringify({ state: message.importActionState, result: message.text }) });
      }
      group.push({ role: 'assistant', content: message.text });
      rounds = rounds.concat([group]).slice(-6);
      question = undefined;
    } else if (message.role === 'error') {
      question = undefined;
    }
  }
  let history: AIChatMessage[] = [];
  rounds.forEach((round: AIChatMessage[]): void => { history = history.concat(round); });
  return history;
}
