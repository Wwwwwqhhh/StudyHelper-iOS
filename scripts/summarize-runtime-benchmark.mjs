import fs from 'node:fs';
import path from 'node:path';
const dir = path.resolve(process.argv[2] || '.local/runtime-benchmark-20261030');
function stats(values) {
  const a = values.filter(Number.isFinite).sort((x, y) => x - y);
  if (!a.length) return undefined;
  const median = a.length % 2 ? a[(a.length - 1) / 2] : (a[a.length / 2 - 1] + a[a.length / 2]) / 2;
  return { n: a.length, median, p95: a[Math.ceil(a.length * 0.95) - 1], min: a[0], max: a.at(-1) };
}
function comparison(before, after) {
  return { before: stats(before), after: stats(after),
    deltaPercent: stats(before) && stats(after) ? (stats(after).median / stats(before).median - 1) * 100 : undefined };
}
const summary = {};
for (const platform of ['android', 'harmony']) {
  const file = path.join(dir, platform + '-raw.json');
  if (!fs.existsSync(file)) continue;
  const report = JSON.parse(fs.readFileSync(file));
  const compare = (rows, field, predicate = () => true) => comparison(
    rows.filter(r => r.version === 'before' && predicate(r)).map(r => r[field]),
    rows.filter(r => r.version === 'after' && predicate(r)).map(r => r[field]));
  const result = {
    startupFirstFrameMs: compare(report.samples, 'firstFrameMs'),
    startupPageLoadedMs: compare(report.samples, 'pageLoadedMs'),
    startupStorageReadyMs: compare(report.samples, 'readyMs'),
    tabVisualConfirmationMs: compare(report.uiSamples, 'confirmedMs'),
    homePssKiB: compare(report.memorySamples, 'pssKiB', r => r.state === 'home'),
    chatPssKiB: compare(report.memorySamples, 'pssKiB', r => r.state === 'chat'),
    homeRssKiB: compare(report.memorySamples, 'rssKiB', r => r.state === 'home'),
    chatRssKiB: compare(report.memorySamples, 'rssKiB', r => r.state === 'chat'),
    passedNavigationChecks: report.checks.filter(r => r.pass).length
  };
  const dbFile = path.join(dir, platform + '-db-raw.json');
  if (fs.existsSync(dbFile)) {
    const rows = JSON.parse(fs.readFileSync(dbFile));
    result.database = {};
    for (const name of rows[0].metrics.map(m => m.name)) {
      const values = version => rows.filter(r => r.version === version).map(r => {
        const m = r.metrics.find(m => m.name === name);
        return m.totalMs / m.operations;
      });
      result.database[name] = comparison(values('before'), values('after'));
    }
    result.nativeDatabaseRunsPassed = rows.filter(r => r.passed).length;
  }
  summary[platform] = result;
}
fs.writeFileSync(path.join(dir, 'summary.json'), JSON.stringify(summary, null, 2));
console.log(JSON.stringify(summary, null, 2));
