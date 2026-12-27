// Anonymous browser fixtures only. No credentials, school login or external requests.
import { createServer } from 'node:http';
import { readFile } from 'node:fs/promises';
const port = Number(process.env.STUDYHELPER_FIXTURE_PORT || 18765);
const root = new URL('./fixtures/course-import/', import.meta.url);
const zhengfangRecords = JSON.parse(await readFile(new URL('zhengfang-records.json', root), 'utf8'));
const files = new Set(['portal.html', 'zhengfang.html', 'zhengfang-api.html', 'qiangzhi.html', 'not-course.html',
  'generic-table.html', 'generic-merged.html', 'generic-list.html', 'generic-grid.html',
  'generic-multicourse.html', 'generic-legend.html', 'generic-partial.html', 'generic-missing.html', 'generic-injection.html']);
files.add('generic-holdout-vertical.html');
files.add('generic-holdout-aria.html');
files.add('generic-portal-table.html');
files.add('generic-detail-table.html');
files.add('generic-nested-table.html');
files.add('generic-no-weeks.html');
const fixtureServer = createServer(async (request, response) => {
  let path = new URL(request.url, 'http://127.0.0.1').pathname.slice(1);
  if (path === 'jwglxt/kbcx/xskbcx_cxXsgrkb.html' && request.method === 'POST') {
    let body = '';
    for await (const chunk of request) { body += chunk; if (body.length > 4096) break; }
    if (!request.headers.cookie?.includes('studyhelper_fixture=1') || body !== 'xnm=2026&xqm=3') {
      response.writeHead(403); return response.end('Fixture session or term missing');
    }
    response.writeHead(200, { 'Content-Type': 'application/json' });
    return response.end(JSON.stringify({kbList:zhengfangRecords}));
  }
  if (path.startsWith('jwglxt/')) path = path.slice('jwglxt/'.length);
  if (!files.has(path)) { response.writeHead(404); return response.end('Not found'); }
  try {
    response.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store',
      ...(path === 'portal.html' ? { 'Set-Cookie': 'studyhelper_fixture=1; HttpOnly; SameSite=Lax; Path=/' } : {}) });
    response.end(await readFile(new URL(path, root)));
  } catch { response.writeHead(500); response.end('Fixture unavailable'); }
}).listen(port, '127.0.0.1', () => console.log('Anonymous fixture server: http://127.0.0.1:' + fixtureServer.address().port + '/portal.html'));
