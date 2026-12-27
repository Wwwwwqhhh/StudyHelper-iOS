import { createServer } from 'node:http';
import { pathToFileURL } from 'node:url';

// Only this public test marker is accepted. Never print request headers/body.
export const marker = 'studyhelper-native-header-probe-NotARealKey_0123+/=';
export function createProbeServer() {
  return createServer((request, response) => {
    const authorizationHeaders = request.rawHeaders.filter((_, i) =>
      i % 2 === 0 && request.rawHeaders[i].toLowerCase() === 'authorization').length;
    const intact = request.method === 'GET' && request.url === '/models' &&
      authorizationHeaders === 1 && request.headers.authorization === 'Bearer ' + marker;
    response.writeHead(intact ? 200 : 422, { 'Content-Type': 'application/json' });
    response.end(JSON.stringify({ data: intact ? [{ id: 'native-auth-header-intact' }] : [] }));
  });
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const server = createProbeServer();
  server.listen(18765, '127.0.0.1', () => {
    console.log('Local native header probe ready on 127.0.0.1:18765. Only the public test marker is accepted.');
  });
}
