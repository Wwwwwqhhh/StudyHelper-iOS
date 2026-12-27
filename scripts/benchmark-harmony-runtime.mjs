import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { createRequire } from 'node:module';
import { performance } from 'node:perf_hooks';

const args = Object.fromEntries(process.argv.slice(2).map(a => a.replace(/^--/, '').split('=')));
for (const key of ['before', 'after', 'out']) if (!args[key]) throw Error('Required --' + key + '=path');
const serial = args.serial || '127.0.0.1:5555';
if (!serial.startsWith('127.0.0.1:')) throw Error('Only local Harmony emulators are supported');
const hdc = args.hdc || 'E:/DevEco Studio/sdk/default/openharmony/toolchains/hdc.exe';
const require = createRequire(import.meta.url);
let sharp;
try { sharp = require('sharp'); }
catch { sharp = require(path.join(process.env.USERPROFILE, '.cache/codex-runtimes/codex-primary-runtime/dependencies/node/node_modules/sharp')); }
const dir = path.resolve(args.out);
fs.mkdirSync(dir, { recursive: true });
const run = (...a) => execFileSync(hdc, ['-t', serial, ...a], { encoding: 'utf8', timeout: 45000, maxBuffer: 16 * 1024 * 1024 });
const shell = command => run('shell', command);
const sleep = ms => new Promise(r => setTimeout(r, ms));
const pkg = 'com.hdukk.studyhelper';
function pid() { return shell('pidof ' + pkg).trim(); }
function screenshot() {
  shell('snapshot_display -f /data/local/tmp/studyhelper-runtime-benchmark.jpeg');
  const file = path.join(dir, 'harmony-current.jpeg');
  run('file', 'recv', '/data/local/tmp/studyhelper-runtime-benchmark.jpeg', file);
  return fs.readFileSync(file);
}
function memory() {
  const process = pid();
  const pss = shell('hidumper --mem ' + process).match(/^\s+Total\s+(\d+)/m);
  const rss = shell('cat /proc/' + process + '/status').match(/^VmRSS:\s*(\d+)/m);
  if (!pss || !rss) throw Error('Missing Harmony memory metrics');
  return { pssKiB: +pss[1], rssKiB: +rss[1] };
}
function flatten(node) {
  const texts = item => [item.attributes?.text, ...(item.children || []).flatMap(texts)];
  const navLabel = node.attributes?.type === 'Button' ?
    texts(node).find(t => ['学伴', '课表', '作业', '错题本'].includes(t)) : undefined;
  return [...(node.attributes ? [{ ...node.attributes, benchmarkNavLabel: navLabel }] : []), ...(node.children || []).flatMap(flatten)];
}
function ui() {
  shell('uitest dumpLayout -p /data/local/tmp/studyhelper-runtime-benchmark.json');
  const file = path.join(dir, 'harmony-layout.json');
  run('file', 'recv', '/data/local/tmp/studyhelper-runtime-benchmark.json', file);
  return flatten(JSON.parse(fs.readFileSync(file, 'utf8').replace(/^\uFEFF/, '')));
}
const desc = n => n.description || '';
function navBounds(nodes) {
  return ['学伴', '课表', '作业', '错题本'].map(label => {
    const node = nodes.find(n => desc(n).startsWith(label + '，') || n.benchmarkNavLabel === label);
    if (!node) throw Error('Missing navigation: ' + label);
    return node.bounds.match(/-?\d+/g).map(Number);
  });
}
async function tapVisible(bounds) {
  const [x0, y0, x1, y1] = bounds;
  const start = performance.now();
  shell(`uitest uiInput click ${Math.round((x0 + x1) / 2)} ${Math.round((y0 + y1) / 2)}`);
  let attempts = 0;
  while (performance.now() - start < 7000) {
    const screen = await sharp(screenshot()).ensureAlpha().raw().toBuffer({ resolveWithObject: true });
    const x = Math.round((x0 + x1) / 2), y = y0 + 8;
    const offset = (y * screen.info.width + x) * 4;
    const distance = [235, 239, 220].reduce((sum, expected, i) => sum + Math.abs(screen.data[offset + i] - expected), 0);
    attempts++;
    if (distance < 25) return { confirmedMs: performance.now() - start, screenshots: attempts };
    await sleep(20);
  }
  throw Error('Selected-tab pixels did not settle');
}
const report = {
  baseline: '12b131ba9a87d0112ae3477eed64347e74ae31be', serial,
  method: 'Debug HAP; ABBA blocks; one excluded warmup/block. Page loaded is loadContent completion, NOT first frame. UI includes injection, snapshot, transfer/decode and animation.',
  samples: [], uiSamples: [], memorySamples: [], checks: []
};
const save = () => fs.writeFileSync(path.join(dir, 'harmony-raw.json'), JSON.stringify(report, null, 2));
const cycles = +(args.cycles || 6);
try {
  for (const [block, version] of ['before', 'after', 'after', 'before'].entries()) {
    shell('aa force-stop ' + pkg);
    const installed = run('install', '-r', path.resolve(args[version]));
    if (!installed.includes('successfully')) throw Error('HAP install failed');
    for (let cycle = -1; cycle < cycles; cycle++) {
      const output = shell(`aa force-stop ${pkg}; sleep 0.5; date +%s.%N; aa start -a EntryAbility -b ${pkg}`);
      if (!output.includes('start ability successfully')) throw Error('Ability start failed');
      const epoch = +(output.match(/^\d+\.\d+/m)?.[0]);
      await sleep(2500);
      const log = shell('hilog -x -v epoch -P ' + pid());
      const time = text => {
        const line = log.split('\n').find(l => l.includes(text));
        if (!line) throw Error('Missing lifecycle log: ' + text);
        return (+line.trim().split(/\s+/)[0] - epoch) * 1000;
      };
      const pageLoadedMs = time('Succeeded in loading the content.');
      const readyMs = time('Study storage ready');
      if (cycle < 0) navBounds(ui());
      if (cycle >= 0) {
        report.samples.push({ block, version, cycle, pageLoadedMs, readyMs });
        report.memorySamples.push({ block, version, state: 'home', ...memory() });
      }
      save();
      console.log(JSON.stringify({ block, version, cycle, pageLoadedMs: Math.round(pageLoadedMs), readyMs: Math.round(readyMs) }));
    }
    const home = ui();
    if (home.some(n => (n.text || '').includes('本地记录读取失败'))) throw Error('Storage read failed');
    const bounds = navBounds(home);
    report.checks.push({ block, version, check: 'home storage ready + navigation', pass: true });
    for (let loop = 0; loop < 3; loop++) {
      for (const tab of [1, 2, 3, 0]) {
        report.uiSamples.push({ block, version, loop, tab, ...await tapVisible(bounds[tab]) });
        await sleep(tab === 3 ? 1800 : 350);
        if (tab === 3) report.memorySamples.push({ block, version, state: 'chat', ...memory() });
        save();
      }
    }
    for (const tab of [1, 2, 3, 0]) {
      await tapVisible(bounds[tab]);
      await sleep(1000);
      const nodes = ui();
      const label = ['学伴', '课表', '作业', '错题本'][tab];
      if (!nodes.some(n => desc(n) === label + '，当前页面' ||
          (n.benchmarkNavLabel === label && n.backgroundColor.toUpperCase() === '#FFEBEFDC'))) throw Error('Wrong active tab');
      if (nodes.some(n => (n.text || '').includes('本地记录读取失败'))) throw Error('Storage read failed');
      report.checks.push({ block, version, check: label + ' selected and no storage error', pass: true });
    }
    fs.writeFileSync(path.join(dir, `harmony-${block}-${version}-home.jpeg`), screenshot());
    save();
  }
} finally {
  shell('aa force-stop ' + pkg);
  run('install', '-r', path.resolve(args.after));
  shell('aa start -a EntryAbility -b ' + pkg);
  save();
}
console.log('Results: ' + path.join(dir, 'harmony-raw.json'));
