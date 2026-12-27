import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';

const args = Object.fromEntries(process.argv.slice(2).map(a => a.replace(/^--/, '').split('=')));
const platform = args.platform;
if (!['android', 'harmony'].includes(platform) || !args.dir) throw Error('Expected --platform=android|harmony --dir=path');
const dir = path.resolve(args.dir);
const serial = args.serial || (platform === 'android' ? 'emulator-5556' : '127.0.0.1:5555');
if (platform === 'android' ? !serial.startsWith('emulator-') : !serial.startsWith('127.0.0.1:')) throw Error('Only local emulators are supported');
const tool = platform === 'android' ? path.join(process.env.LOCALAPPDATA, 'Android/Sdk/platform-tools/adb.exe') : 'E:/DevEco Studio/sdk/default/openharmony/toolchains/hdc.exe';
const run = (...a) => execFileSync(tool, [platform === 'android' ? '-s' : '-t', serial, ...a], { encoding: 'utf8', maxBuffer: 20 * 1024 * 1024, timeout: 45000 });
const shell = command => run('shell', command);
const pkg = 'com.hdukk.studyhelper';
const extension = platform === 'android' ? 'apk' : 'hap';
const stop = () => shell(platform === 'android' ? 'am force-stop ' + pkg : 'aa force-stop ' + pkg);
const start = () => shell(platform === 'android' ? 'am start -W -n ' + pkg + '/.EntryEntryAbilityActivity' : 'aa start -a EntryAbility -b ' + pkg);
const rows = [];
const save = () => fs.writeFileSync(path.join(dir, platform + '-db-raw.json'), JSON.stringify(rows, null, 2));
try {
  for (const [block, version] of ['before', 'after', 'after', 'before'].entries()) {
    stop();
    const installed = run('install', '-r', path.join(dir, 'probe-' + version + '.' + extension));
    if (!/success/i.test(installed)) throw Error('Probe installation failed');
    start();
    const deadline = Date.now() + 120000;
    let complete = false;
    while (Date.now() < deadline) {
      await new Promise(r => setTimeout(r, 1000));
      const process = shell('pidof ' + pkg).trim();
      const log = platform === 'android' ? shell('logcat -d -v epoch --pid=' + process) : shell('hilog -x -v epoch -P ' + process);
      const failure = log.split('\n').find(l => l.includes('SHDBBENCH_FAIL'));
      if (failure) throw Error(failure);
      if (!log.includes('SHDBBENCH_DONE ' + version)) continue;
      const results = log.split('\n').filter(l => l.includes('SHDBBENCH_RESULT '))
        .map(l => JSON.parse(l.slice(l.indexOf('SHDBBENCH_RESULT ') + 'SHDBBENCH_RESULT '.length)));
      if (results.length !== 3 || results.some(r => !r.passed || r.version !== version)) throw Error('Incomplete native benchmark');
      rows.push(...results.map(r => ({ block, ...r })));
      save();
      console.log(JSON.stringify({ platform, block, version, passed: results.length, metrics: results[0].metrics.length }));
      complete = true;
      break;
    }
    if (!complete) throw Error('Native benchmark timed out');
  }
} finally {
  stop();
  run('install', '-r', path.join(dir, 'after.' + extension));
  start();
  save();
}
console.log('Restored uninstrumented current app: ' + platform);
