// Exercise the actual runtime writer against real temporary files through a Node native-API adapter.
import assert from 'node:assert/strict';
import test from 'node:test';
import * as disk from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { stripTypeScriptTypes } from 'node:module';

const handles = new Map();
const nativeFs = {
  OpenMode: { CREATE: 1, READ_WRITE: 2, TRUNC: 4 },
  async access(path) {
    try { await disk.access(path); return true; } catch (error) {
      if (error.code === 'ENOENT') return false;
      throw error;
    }
  },
  async open(path) {
    const handle = await disk.open(path, 'w+');
    handles.set(handle.fd, handle);
    return { fd: handle.fd };
  },
  async write(fd, text) { return (await handles.get(fd).write(Buffer.from(text))).bytesWritten; },
  async fsync(fd) { await handles.get(fd).sync(); },
  async close(file) { const handle = handles.get(file.fd); handles.delete(file.fd); await handle.close(); },
  async readText(path) { return disk.readFile(path, 'utf8'); },
  async rename(from, to) { await disk.rename(from, to); },
  async unlink(path) { await disk.unlink(path); }
};
globalThis.__studyHelperFs = nativeFs;
const source = (await disk.readFile(new URL(
  '../entry/src/main/ets/services/AIConfigRuntimeStore.ets', import.meta.url), 'utf8'))
  .replace(/^import\s+.*from\s+['"].*['"];?\r?\n/gm, '');
const { AIConfigRuntimeStore } = await import('data:text/javascript;base64,' + Buffer.from(
  'const fs=globalThis.__studyHelperFs;\n' + stripTypeScriptTypes(source, { mode: 'transform' })).toString('base64'));

async function fixture(t) {
  const dir = await disk.mkdtemp(join(tmpdir(), 'studyhelper-runtime-test-'));
  t.after(async () => {
    for (const name of ['ai-config.runtime.json', 'ai-config.runtime.json.tmp']) {
      await disk.unlink(join(dir, name)).catch(error => { if (error.code !== 'ENOENT') throw error; });
    }
    await disk.rmdir(dir);
  });
  return { dir, store: new AIConfigRuntimeStore(dir) };
}

test('missing private config falls back; saved Unicode text survives replacement and restart', async t => {
  const f = await fixture(t);
  assert.equal(await f.store.readConfigText(), undefined);
  await f.store.saveConfigText('{"model":"学术模型"}');
  await f.store.saveConfigText('{"model":"new-model"}');
  assert.equal(await new AIConfigRuntimeStore(f.dir).readConfigText(), '{"model":"new-model"}');
  assert.equal(await nativeFs.access(join(f.dir, 'ai-config.runtime.json.tmp')), false);
});

test('short native write does not overwrite existing active config', async t => {
  const f = await fixture(t);
  await f.store.saveConfigText('original');
  const originalWrite = nativeFs.write;
  nativeFs.write = (fd, text) => originalWrite(fd, text.slice(0, 3));
  try {
    await assert.rejects(f.store.saveConfigText('{"model":"replacement"}'));
  } finally { nativeFs.write = originalWrite; }
  assert.equal(await f.store.readConfigText(), 'original');
  assert.equal(await nativeFs.access(join(f.dir, 'ai-config.runtime.json.tmp')), false);
});

test('failed atomic rename retains original config and removes temporary file', async t => {
  const f = await fixture(t);
  await f.store.saveConfigText('original');
  const rename = nativeFs.rename;
  nativeFs.rename = async () => { throw new Error('rename failed'); };
  try { await assert.rejects(f.store.saveConfigText('replacement')); }
  finally { nativeFs.rename = rename; }
  assert.equal(await f.store.readConfigText(), 'original');
  assert.equal(await nativeFs.access(join(f.dir, 'ai-config.runtime.json.tmp')), false);
  assert.equal(handles.size, 0);
});
