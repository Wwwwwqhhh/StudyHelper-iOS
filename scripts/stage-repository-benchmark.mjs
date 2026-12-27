import fs from 'node:fs';
import path from 'node:path';

const [rootArg, version] = process.argv.slice(2);
if (!['before', 'after'].includes(version)) throw Error('Expected worktree root and before|after');
const root = path.resolve(rootArg);
const workspace = path.resolve(new URL('..', import.meta.url).pathname.replace(/^\/([A-Z]:)/i, '$1'));
if (!root.startsWith(path.join(workspace, '.local') + path.sep)) throw Error('Only an isolated .local worktree is allowed');
if (!fs.statSync(path.join(root, '.git')).isFile()) throw Error('Expected detached Git worktree');
const ets = path.join(root, 'entry/src/main/ets');
if (version === 'after') {
  // Preserve the native adapter until the common instrumentation below is applied.
  fs.cpSync(path.join(workspace, 'entry/src/main/ets'), ets, { recursive: true });
}
const nativePath = path.join(ets, 'services/NativeStudyDatabase.ets');
let native = fs.readFileSync(nativePath, 'utf8');
if (!native.includes("name: 'studyhelper.db'")) throw Error('Native adapter is already instrumented');
native = native.replace('openStudyRepository(context: common.Context)', "openStudyRepository(context: common.Context, databaseName: string = 'studyhelper.db')")
  .replace("name: 'studyhelper.db'", 'name: databaseName');
fs.writeFileSync(nativePath, native);
fs.copyFileSync(new URL('./fixtures/RepositoryBenchmarkProbe.ets', import.meta.url), path.join(ets, 'services/RepositoryBenchmarkProbe.ets'));
const ability = path.join(ets, 'entryability/EntryAbility.ets');
let entry = fs.readFileSync(ability, 'utf8');
entry = "import { runNativeRepositoryBenchmark } from '../services/RepositoryBenchmarkProbe';\n" + entry;
entry = entry.replace("console.info('Succeeded in loading the content.');", "console.info('Succeeded in loading the content.');\n      setTimeout(() => { runNativeRepositoryBenchmark(this.context, '" + version + "'); }, 5000);");
fs.writeFileSync(ability, entry);
console.log('Staged anonymous native repository probe in isolated worktree: ' + version);
