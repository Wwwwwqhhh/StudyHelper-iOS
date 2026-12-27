import deviceInfo from '@ohos.deviceInfo';
import { RuntimePlatform, resolveRuntimePlatform } from './RuntimePlatform';

export function currentPlatform(): RuntimePlatform {
  return resolveRuntimePlatform(deviceInfo.osFullName);
}
