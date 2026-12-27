import { describe, expect, it } from '@ohos/hypium';
import { loadAgentGraph } from '../../../main/ets/agent/NativeAgentEnvironment';
import { AgentRuntimePorts, AgentRunRequest, AgentRunOutcome } from '../../../main/ets/agent/AgentModels';
import { collectionProbe } from './NativeCollectionsProbe';
import { AIConfiguration } from '../../../main/ets/models/AIConfigModels';
import { AIHttpTransport, AIHttpRequest, AIHttpResponse, AICredentialProvider } from '../../../main/ets/models/AIChatModels';
import { OpenAIChatService } from '../../../main/ets/services/OpenAIChatService';
import { AIConversation } from '../../../main/ets/services/AIConversation';

class AnonymousModelPorts implements AgentRuntimePorts {
  calls: number = 0;
  async complete(messages: string, tools: string): Promise<string> {
    this.calls++;
    return '{"status":"success","text":"anonymous-native-answer"}';
  }
  async execute(name: string, args: string, callId: string): Promise<string> {
    throw new Error('No tool expected in anonymous text probe');
  }
  isCancelled(): boolean { return false; }
}
class AnonymousHttpTransport implements AIHttpTransport {
  calls: number = 0;
  async send(request: AIHttpRequest): Promise<AIHttpResponse> {
    this.calls++;
    return { statusCode: 200, body: '{"choices":[{"message":{"role":"assistant","content":"anonymous-formal-answer"},"finish_reason":"stop"}]}' };
  }
  cancel(): void {}
}
class AnonymousCredentials implements AICredentialProvider {
  getKey(id: string): string { return 'not-a-real-api-key'; }
}
class CompositeModelPorts implements AgentRuntimePorts {
  calls: number = 0;
  tools: number = 0;
  async complete(messages: string, definitions: string): Promise<string> {
    this.calls++;
    if (this.calls < 3) return this.calls === 1 ?
      '{"status":"tools","toolCalls":[{"id":"c1","type":"function","function":{"name":"query_a","arguments":"{}"}}]}' :
      '{"status":"tools","toolCalls":[{"id":"c2","type":"function","function":{"name":"query_b","arguments":"{}"}}]}';
    if (!messages.includes('anonymous-query-a') || !messages.includes('anonymous-query-b')) throw new Error('Missing tool feedback');
    return '{"status":"success","text":"anonymous-composite-answer"}';
  }
  async execute(name: string, args: string, callId: string): Promise<string> {
    this.tools++;
    return name === 'query_a' ? '{"status":"ok","data":"anonymous-query-a","message":"","actionId":""}' :
      '{"status":"ok","data":"anonymous-query-b","message":"","actionId":""}';
  }
  isCancelled(): boolean { return false; }
}

export default function nativeStudyAgentTest() {
  describe('NativeStudyAgentTest', () => {
    it('plain_text_graph_reaches_anonymous_model', 0, async () => {
      console.info('Native collections probe: ' + collectionProbe());
      const graph = await loadAgentGraph();
      const ports = new AnonymousModelPorts();
      const request: AgentRunRequest = { runId: 'native-graph-probe', sessionId: 'anonymous-native-probe',
        userText: 'anonymous question', historyJson: '[]', toolsJson: '[]', nowDate: '2026-11-01' };
      const result: AgentRunOutcome = JSON.parse(await graph.runGraph(JSON.stringify(request), ports)) as AgentRunOutcome;
      console.info('Native study graph probe: ' + JSON.stringify(result));
      expect(result.status).assertEqual('completed');
      expect(result.text).assertEqual('anonymous-native-answer');
      expect(ports.calls).assertEqual(1);
    });
    it('two_tools_complete_three_model_rounds', 0, async () => {
      const graph = await loadAgentGraph();
      const ports = new CompositeModelPorts();
      const request: AgentRunRequest = { runId: 'native-composite-probe', sessionId: 'anonymous-composite',
        userText: 'anonymous question', historyJson: '[]', nowDate: '2026-11-01',
        toolsJson: '[{"type":"function","function":{"name":"query_a","parameters":{"type":"object","properties":{}}}},{"type":"function","function":{"name":"query_b","parameters":{"type":"object","properties":{}}}}]' };
      const result: AgentRunOutcome = JSON.parse(await graph.runGraph(JSON.stringify(request), ports)) as AgentRunOutcome;
      expect(result.status).assertEqual('completed');
      expect(result.text).assertEqual('anonymous-composite-answer');
      expect(ports.calls).assertEqual(3);
      expect(ports.tools).assertEqual(2);
    });
    it('formal_conversation_reuses_model_bridge_on_native_engine', 0, async () => {
      const config: AIConfiguration = { schemaVersion: 1, activeProfile: 'anonymous', connectTimeoutMs: 5000, readTimeoutMs: 5000,
        profiles: [{ id: 'anonymous', displayName: 'anonymous', provider: 'anonymous', protocol: 'openai-chat-completions',
          baseUrl: 'https://example.com/v1', model: 'anonymous', credentialId: 'anonymous', supportsAudioInput: false, supportsToolCalling: false }] };
      const transport = new AnonymousHttpTransport();
      const conversation = new AIConversation(new OpenAIChatService(transport, new AnonymousCredentials()));
      const result = await conversation.send(config, 'anonymous question', '', 'native-formal-probe');
      expect(result.status).assertEqual('success');
      expect(result.text).assertEqual('anonymous-formal-answer');
      expect(transport.calls).assertEqual(1);
      expect(conversation.isBusy()).assertFalse();
    });
  });
}
