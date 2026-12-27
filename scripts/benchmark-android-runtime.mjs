import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { createRequire } from 'node:module';
import { performance } from 'node:perf_hooks';

const args = Object.fromEntries(process.argv.slice(2).map(a => a.replace(/^--/, '').split('=')));
for (const key of ['before', 'after', 'out']) if (!args[key]) throw Error('Required --' + key + '=path');
const serial = args.serial || 'emulator-5556';
if (!serial.startsWith('emulator-')) throw Error('Only local Android emulators are supported');
const adb = path.join(process.env.LOCALAPPDATA, 'Android/Sdk/platform-tools/adb.exe');
const require = createRequire(import.meta.url);
let PNG;
try { ({ PNG } = require('pngjs')); }
catch { ({ PNG } = require(path.join(process.env.USERPROFILE, '.cache/codex-runtimes/codex-primary-runtime/dependencies/node/node_modules/pngjs'))); }
const dir = path.resolve(args.out);
fs.mkdirSync(dir, { recursive: true });
const run = (...a) => execFileSync(adb, ['-s', serial, ...a], { encoding: 'utf8', timeout: 45000, maxBuffer: 8 * 1024 * 1024 });
const shell = (...a) => run('shell', ...a);
const sleep = ms => new Promise(r => setTimeout(r, ms));
const pkg = 'com.hdukk.studyhelper';
const component = pkg + '/.EntryEntryAbilityActivity';
const png = () => execFileSync(adb, ['-s', serial, 'exec-out', 'screencap', '-p'], { timeout: 15000, maxBuffer: 20 * 1024 * 1024 });
function memory() {
  const t = shell('dumpsys', 'meminfo', pkg);
  const m = /TOTAL PSS:\s*(\d+)\s+TOTAL RSS:\s*(\d+)/.exec(t);
  if (!m) throw Error('Missing memory metrics');
  return { pssKiB: +m[1], rssKiB: +m[2] };
}
function ui() {
  shell('uiautomator', 'dump', '/sdcard/studyhelper-runtime-benchmark.xml');
  return shell('cat', '/sdcard/studyhelper-runtime-benchmark.xml');
}
function navBounds(xml) {
  return ['学伴', '课表', '作业', '错题本'].map(label => {
    const node = [...xml.matchAll(/<node\s[^>]*>/g)].map(m => m[0]).find(n => n.includes('content-desc="' + label + '，'));
    if (!node) throw Error('Missing navigation: ' + label);
    return node.match(/bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"/).slice(1).map(Number);
  });
}
async function tapVisible(bounds) {
  const [x0, y0, x1, y1] = bounds;
  const start = performance.now();
  shell('input', 'tap', String(Math.round((x0 + x1) / 2)), String(Math.round((y0 + y1) / 2)));
  let attempts = 0;
  while (performance.now() - start < 5000) {
    const screen = PNG.sync.read(png());
    // Stable inner background pixel, clear of icon/text and rounded corners.
    const x = Math.round((x0 + x1) / 2), y = y0 + 8;
    const offset = (y * screen.width + x) * 4;
    const distance = [235, 239, 220].reduce((sum, expected, i) => sum + Math.abs(screen.data[offset + i] - expected), 0);
    attempts++;
    if (distance < 12) return { confirmedMs: performance.now() - start, screenshots: attempts };
    await sleep(20);
  }
  throw Error('Selected-tab pixels did not settle');
}
const report = {
  baseline: '12b131ba9a87d0112ae3477eed64347e74ae31be', serial,
  method: 'Debug APK, same AVD/data; ABBA blocks; one excluded warmup per block; process cold start without cache/data clear. UI time includes adb injection, screenshot transport/decode and navigation animation; not pure frame latency.',
  android: shell('getprop', 'ro.build.version.release').trim(), abi: shell('getprop', 'ro.product.cpu.abi').trim(),
  samples: [], uiSamples: [], memorySamples: [], checks: []
};
const save = () => fs.writeFileSync(path.join(dir, 'android-raw.json'), JSON.stringify(report, null, 2));
const cycles = +(args.cycles || 6);
try {
  for (const [block, version] of ['before', 'after', 'after', 'before'].entries()) {
    shell('am', 'force-stop', pkg);
    run('install', '-r', path.resolve(args[version]));
    for (let cycle = -1; cycle < cycles; cycle++) {
      const output = shell(`am force-stop ${pkg}; sleep 0.5; date +%s.%N; am start -W -n ${component}`);
      const epoch = +(output.match(/^\d+\.\d+/m)?.[0]);
      const firstFrameMs = +(output.match(/TotalTime:\s*(\d+)/)?.[1]);
      if (!Number.isFinite(firstFrameMs)) throw Error('Invalid startup timing');
      await sleep(2000);
      const pid = shell('pidof', pkg).trim();
      const log = shell('logcat', '-d', '-v', 'epoch', '--pid=' + pid);
      const readyLine = log.split('\n').find(l => l.includes('Study storage ready'));
      if (!readyLine) throw Error('Local data did not finish loading');
      const readyMs = (+readyLine.trim().split(/\s+/)[0] - epoch) * 1000;
      if (cycle >= 0) {
        report.samples.push({ block, version, cycle, firstFrameMs, readyMs });
        report.memorySamples.push({ block, version, state: 'home', ...memory() });
      }
      save();
      console.log(JSON.stringify({ block, version, cycle, firstFrameMs, readyMs: Math.round(readyMs) }));
    }
    const home = ui();
    if (home.includes('本地记录读取失败')) throw Error('Storage error on home');
    const bounds = navBounds(home);
    report.checks.push({ block, version, check: 'home storage ready + navigation', pass: true });
    for (let loop = 0; loop < 3; loop++) {
      for (const tab of [1, 2, 3, 0]) {
        const result = await tapVisible(bounds[tab]);
        report.uiSamples.push({ block, version, loop, tab, ...result });
        // Wait until all work from this switch has settled before the next tap.
        await sleep(tab === 3 ? 1800 : 350);
        if (tab === 3) report.memorySamples.push({ block, version, state: 'chat', ...memory() });
        save();
      }
    }
    // Assert semantic state too: pixels alone do not establish correct navigation.
    for (const tab of [1, 2, 3, 0]) {
      await tapVisible(bounds[tab]);
      await sleep(1000);
      const tree = ui();
      const labels = ['学伴', '课表', '作业', '错题本'];
      if (!tree.includes('content-desc="' + labels[tab] + '，当前页面"')) throw Error('Wrong active tab');
      if (tree.includes('本地记录读取失败')) throw Error('Storage read error');
      report.checks.push({ block, version, check: labels[tab] + ' selected and no storage error', pass: true });
    }
    fs.writeFileSync(path.join(dir, `android-${block}-${version}-home.png`), png());
    save();
  }
} finally {
  // Leave the requested current implementation installed, preserving app data.
  shell('am', 'force-stop', pkg);
  run('install', '-r', path.resolve(args.after));
  shell('am', 'start', '-W', '-n', component);
  save();
}
console.log('Results: ' + path.join(dir, 'android-raw.json'));
