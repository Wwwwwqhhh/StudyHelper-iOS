import assert from 'node:assert/strict';
import test from 'node:test';
import { readFile } from 'node:fs/promises';
import { stripTypeScriptTypes } from 'node:module';
import { resolveRuntimePlatform } from '../entry/src/main/ets/services/RuntimePlatform.js';

const source = (await readFile(new URL('../entry/src/main/ets/entryability/EntryAbility.ets', import.meta.url), 'utf8'))
  .replace(/^import .*;\r?\n/gm, '');
let moduleSequence = 0;

async function entry(osFullName) {
  const prefix = `class UIAbility {}
    const currentPlatform = () => ${JSON.stringify(resolveRuntimePlatform(osFullName))};
    const KeyboardAvoidMode = { RESIZE: 'resize-page' };
    export const values = new Map();
    export const voiceEnds=[];const endActiveVoiceChat=()=>voiceEnds.push(true);
    const AppStorage = { setOrCreate(key, value) { values.set(key, value); } };
    const console = { info() {}, error() {}, warn() {} };`;
  const module = await import('data:text/javascript;base64,' +
    Buffer.from(stripTypeScriptTypes(prefix + source, { mode: 'transform' }) +
      '\n// instance ' + moduleSequence++).toString('base64'));
  return { ability: new module.default(), values: module.values, voiceEnds: module.voiceEnds };
}

test('Android applies page resizing only after the main page has loaded', async () => {
  const { ability } = await entry('Android 14');
  const modes = [];
  const main = mainWindow();
  const uiContext = main.getUIContext();
  uiContext.setKeyboardAvoidMode = mode => modes.push(mode);
  main.getUIContext = () => uiContext;
  let loaded;
  ability.onWindowStageCreate({
    loadContent(route, callback) { assert.equal(route, 'pages/Index'); loaded = callback; },
    getMainWindowSync() { return main; }
  });
  assert.deepEqual(modes, []);
  loaded({ code: 0 });
  assert.deepEqual(modes, ['resize-page']);
});

test('Harmony keeps its existing keyboard policy', async () => {
  const { ability, values } = await entry('HarmonyOS 6.0');
  let windowReads = 0;
  ability.onWindowStageCreate({
    loadContent(_route, callback) { callback({ code: 0 }); },
    getMainWindowSync() { windowReads++; return {}; }
  });
  assert.equal(windowReads, 0);
  assert.equal(values.size, 0);
});

test('iOS does not execute Android keyboard-window hooks', async () => {
  const { ability, values } = await entry('iOS 18.1');
  let reads = 0;
  ability.onWindowStageCreate({loadContent(_route, done) {done({code:0});},getMainWindowSync(){reads++;}});
  assert.equal(reads,0);assert.equal(values.size,0);
});

test('a failed page load does not access the missing UI context', async () => {
  const { ability } = await entry('Android 14');
  let windowReads = 0;
  ability.onWindowStageCreate({
    loadContent(_route, callback) { callback({ code: 123 }); },
    getMainWindowSync() { windowReads++; return {}; }
  });
  assert.equal(windowReads, 0);
});

function mainWindow() {
  const callbacks = new Map();
  return {
    callbacks,
    getUIContext() { return { setKeyboardAvoidMode() {}, px2vp(px) { return px / 2; } }; },
    getWindowProperties() { return { windowRect: { width: 1000, height: 2000 } }; },
    on(event, callback) { callbacks.set(event, callback); },
    off(event, callback) { if (callbacks.get(event) === callback) callbacks.delete(event); }
  };
}

test('Android publishes the full window height in vp and updates it on rotation', async () => {
  const { ability, values } = await entry('Android 14');
  const main = mainWindow();
  ability.onWindowStageCreate({
    loadContent(_route, callback) { callback({ code: 0 }); },
    getMainWindowSync() { return main; }
  });
  assert.equal(values.get('androidWindowHeightVp'), 1000);
  assert.equal(typeof main.callbacks.get('windowSizeChange'), 'function');
  main.callbacks.get('windowSizeChange')({ width: 2000, height: 1000 });
  assert.equal(values.get('androidWindowHeightVp'), 500);
});

test('destroying the stage removes only its window listener and clears the old height', async () => {
  const { ability, values, voiceEnds } = await entry('Android 14');
  const main = mainWindow();
  const otherListener = () => {};
  main.callbacks.set('unrelated', otherListener);
  ability.onWindowStageCreate({
    loadContent(_route, callback) { callback({ code: 0 }); },
    getMainWindowSync() { return main; }
  });
  ability.onWindowStageDestroy();
  assert.equal(voiceEnds.length,1);
  assert.equal(main.callbacks.has('windowSizeChange'), false);
  assert.equal(main.callbacks.get('unrelated'), otherListener);
  assert.equal(values.get('androidWindowHeightVp'), 0);
});
