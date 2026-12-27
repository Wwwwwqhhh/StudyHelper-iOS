import { common } from '@kit.AbilityKit';
import BuildProfile from 'BuildProfile';
import { aiConfigService } from './AIConfigService';
import { AIConfigResourceReader } from './AIConfigResourceReader';
import { aiCredentialStore } from './AICredentialStore';
import { AIConfigRuntimeStore } from './AIConfigRuntimeStore';

let startup: Promise<void> | undefined = undefined;
let credentialContext: common.Context | undefined = undefined;

export function setAICredentialContext(context: common.Context): void {
  credentialContext = context;
}

export function getAIStorageContext(context: common.Context): common.Context {

  return credentialContext === undefined ? context : credentialContext;
}

async function loadAIResources(context: common.Context): Promise<void> {
  const storageContext: common.Context = credentialContext === undefined ? context : credentialContext;
  await aiConfigService.initialize(new AIConfigResourceReader(context.resourceManager, BuildProfile.DEBUG),
    new AIConfigRuntimeStore(storageContext.filesDir));
  const profile = aiConfigService.getActiveProfile();

  await aiCredentialStore.initialize(storageContext, profile === undefined ? '' : profile.credentialId);
}

export function initializeAIResources(context: common.Context): Promise<void> {

  if (startup === undefined) {
    startup = loadAIResources(context);
  }
  return startup;
}
