
import { execFileSync } from 'node:child_process';
import { cpSync, existsSync, mkdtempSync, readFileSync, renameSync, rmSync, statSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('../', import.meta.url));
const ios = join(root, '.arkui-x', 'ios');
const [devEco, sdk] = process.argv.slice(2);
if (!devEco || !sdk) throw Error('用法: node scripts/prepare-ios-assets.mjs <DevEco 目录> <包含 engine 的 ArkUI-X SDK 目录>');
const studio = resolve(devEco);
const system = resolve(sdk, 'engine/systemres');
const node = join(studio, 'tools/node', process.platform === 'win32' ? 'node.exe' : 'bin/node');
const hvigor = join(studio, 'tools/hvigor/bin/hvigorw.js');
for (const file of [hvigor, join(system, 'resources.index'), join(ios, 'app.xcodeproj/project.pbxproj')]) {
  if (!existsSync(file)) throw Error('缺少构建文件 ' + file);
}
execFileSync(existsSync(node) ? node : process.execPath,
  [hvigor, 'default@CompileArkTS', '-p', 'module=entry', '--no-daemon'], {
    cwd: root, stdio: 'inherit',
    env: { ...process.env, JAVA_HOME: process.env.JAVA_HOME || join(studio, 'jbr'),
      DEVECO_SDK_HOME: process.env.DEVECO_SDK_HOME || join(studio, 'sdk') }
  });

const build = join(root, 'entry/build/default/intermediates');
const ets = join(build, 'loader_out/default/ets');
const res = join(build, 'res/default');
const abc = readFileSync(join(ets, 'modules.abc'));
for (const marker of ['StudyHelperIOS', 'IOSPageEvents', 'IOSSpeechCapture', 'IOSScheduleWidget', 'IOSQuestionImage']) {
  if (!abc.includes(marker)) throw Error('ArkTS 产物缺少 iOS 模块 ' + marker);
}
const target = join(ios, 'arkui-x');
const temporary = mkdtempSync(join(ios, '.assets-'));
const staged = join(temporary, 'arkui-x');
const previous = join(temporary, 'previous');
try {
  const entry = join(staged, 'entry');
  cpSync(ets, join(entry, 'ets'), { recursive: true, filter: path => !path.endsWith('.map') });
  for (const name of ['resources', 'resources.index', 'module.json']) {
    cpSync(join(res, name), join(entry, name), { recursive: true,
      filter: path => !/ai-(config|credentials)\.local\.json$/i.test(path) });
  }
  cpSync(system, join(staged, 'systemres'), { recursive: true });
  for (const name of ['resources.index', 'module.json', 'ets/modules.abc']) {
    if (!statSync(join(entry, name)).size) throw Error('空的 iOS 资源 ' + name);
  }
  if (existsSync(target)) renameSync(target, previous);
  try {
    renameSync(staged, target);
  } catch (error) {
    if (existsSync(previous)) renameSync(previous, target);
    throw error;
  }
  if (existsSync(previous)) rmSync(previous, { recursive: true });
} finally {

  if (!existsSync(previous)) rmSync(temporary, { recursive: true });
}
console.log('iOS 共享资源已更新到 ' + target);
