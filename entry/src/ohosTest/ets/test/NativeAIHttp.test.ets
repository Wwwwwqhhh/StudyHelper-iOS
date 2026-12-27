import { describe, expect, it } from '@ohos/hypium';
import { NativeAIHttpTransport } from '../../../main/ets/services/AIHttpTransport';

// Requires scripts/native-ai-header-probe.mjs and the documented hdc rport.
// This suite uses no configuration store, credential store or real API key.
export default function nativeAIHttpTest() {
  describe('NativeAIHttpHeaderTest', () => {
    it('sends_exact_bearer_header_to_local_receiver', 0, async () => {
      const transport = new NativeAIHttpTransport();
      const response = await transport.send({
        method: 'GET', url: 'http://127.0.0.1:18765/models',
        apiKey: 'studyhelper-native-header-probe-NotARealKey_0123+/=', body: '',
        connectTimeoutMs: 5000, readTimeoutMs: 5000
      });
      expect(response.statusCode).assertEqual(200);
      expect(response.body).assertEqual('{"data":[{"id":"native-auth-header-intact"}]}');
    });
  });
}
