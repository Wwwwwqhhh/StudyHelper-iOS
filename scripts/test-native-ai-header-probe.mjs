import assert from 'node:assert/strict';
import test from 'node:test';
import { createProbeServer, marker } from './native-ai-header-probe.mjs';

test('local receiver accepts exact marker and rejects missing or altered authorization', async () => {
  const server = createProbeServer();
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  const endpoint = `http://127.0.0.1:${server.address().port}/models`;
  try {
    for (const [authorization, status] of [[undefined,422],['Bearer changed-marker',422],['Bearer '+marker,200]]) {
      const response = await fetch(endpoint, { headers: authorization ? { Authorization: authorization } : {} });
      assert.equal(response.status, status);
      assert.deepEqual(await response.json(), {data: status === 200 ? [{id:'native-auth-header-intact'}] : []});
    }
  } finally {
    server.closeAllConnections();
    await new Promise(resolve => server.close(resolve));
  }
});
