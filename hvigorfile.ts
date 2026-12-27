// Script for compiling build behavior. It is built in the build plug-in and cannot be modified currently.
import { AppTasksForArkUIX } from '@ohos/hvigor-ohos-arkui-x-plugin';
import { hvigorWorkerModules } from './hvigor/worker-modules';

export default {
  system: AppTasksForArkUIX, /* Built-in plugin of Hvigor. It cannot be modified. */
  plugins: [hvigorWorkerModules]
}
