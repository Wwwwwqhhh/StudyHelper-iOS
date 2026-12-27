import { iosCall } from './IOSBridge.js';
export function pickFiles() { return iosCall('pickKnowledge', {}, 600000); }
