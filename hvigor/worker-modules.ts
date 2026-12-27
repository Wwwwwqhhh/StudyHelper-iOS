
import type { HvigorPlugin } from '@ohos/hvigor';
import * as fs from 'node:fs';
import * as path from 'node:path';

export const hvigorWorkerModules: HvigorPlugin = {
  pluginId: 'studyhelper-hvigor-worker-modules',
  apply(node) {

    const coreDirectory = path.dirname(require.resolve('@ohos/hvigor/package.json'));
    const modulesDirectory = path.join(node.getNodePath(), '.hvigor', 'worker-node-modules');
    const alias = path.join(modulesDirectory, '@ohos', 'hvigor');
    fs.mkdirSync(path.dirname(alias), { recursive: true });

    let existing: fs.Stats | undefined;
    try {
      existing = fs.lstatSync(alias);
    } catch (error) {
      if ((error as NodeJS.ErrnoException).code !== 'ENOENT') throw error;
    }
    if (existing) {

      if (!existing.isSymbolicLink()) {
        throw new Error(`Hvigor worker module alias is not a symbolic link: ${alias}`);
      }
      if (fs.readlinkSync(alias) !== coreDirectory) {
        fs.unlinkSync(alias);
        existing = undefined;
      }
    }
    if (!existing) {

      fs.symlinkSync(coreDirectory, alias, process.platform === 'win32' ? 'junction' : 'dir');
    }


    const modulePaths = (process.env.NODE_PATH || '').split(path.delimiter).filter(Boolean);
    process.env.NODE_PATH = [...new Set([modulesDirectory, ...modulePaths])].join(path.delimiter);
  }
};
