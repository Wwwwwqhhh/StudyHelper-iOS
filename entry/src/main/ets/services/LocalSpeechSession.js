
export function createLocalSpeechRuntime(backend) {
  let queue = Promise.resolve(), preparation, directory = '', revision = 0;
  const schedule = action => {
    const result = queue.then(action);
    queue = result.catch(() => {});
    return result;
  };
  return {
    prepare(path) {

      if (preparation && directory === path) return preparation;
      const generation = revision;
      directory = path;
      const pending = schedule(async () => {
        if (generation !== revision) return;
        const began = Date.now();
        await backend.prepare(path);
        console.info('LocalSpeech model preparation ms: ' + (Date.now() - began));
      });
      preparation = pending;
      const settled = () => { if (preparation === pending) preparation = undefined; };
      pending.then(settled, settled);
      return pending;
    },
    createSession(path) {
      const generation = revision;
      return createLocalSpeech({
        open: directory => schedule(async () => {
          if (generation !== revision) throw Error('本地识别准备已取消');
          const began = Date.now();
          const handle = await backend.open(directory);
          console.info('LocalSpeech session open ms: ' + (Date.now() - began));
          return handle;
        }),
        accept: (handle, bytes, final) => backend.accept(handle, bytes, final),
        close: handle => schedule(() => backend.close(handle))
      }, path);
    },
    release() {

      revision++;
      preparation = undefined;
      directory = '';
      return schedule(() => backend.release());
    }
  };
}

export function createLocalSpeech(backend, directory) {
  let handle = '', active = false, listener, pending = new Uint8Array(0);
  let queue = Promise.resolve(), queuedBytes = 0, failed = false;
  const emit = (state, text) => { if (active) listener({ state, text }); };
  const enqueue = (bytes, final = false) => {

    queuedBytes += bytes.length;
    if (queuedBytes > 128000) {
      if (!failed) { failed = true; emit('error', '本地识别处理不及时，请缩短录音后重试'); }
      return;
    }
    queue = queue.then(async () => {
      if (!active || failed) return;
      const text = await backend.accept(handle, bytes, final);
      if (active) emit(final ? 'result' : 'partial', text);
    }).catch(() => {
      if (!failed) { failed = true; emit('error', 'Paraformer 本地识别失败，请重试或选择云端识别'); }
    }).finally(() => { queuedBytes -= bytes.length; });
  };
  return {
    requiresPcm: true,
    async start(_id, callback) {
      listener = callback; active = true;
      const opened = await backend.open(directory);
      if (!active) { await backend.close(opened); return; }
      handle = opened;
    },
    write(bytes) {
      if (!active || failed) return;
      const merged = new Uint8Array(pending.length + bytes.length);
      merged.set(pending); merged.set(bytes, pending.length); pending = merged;

      if (pending.length >= 6400) { const batch = pending; pending = new Uint8Array(0); enqueue(batch); }
    },
    async writeBuffered(bytes) {
      this.write(bytes);
      await queue;
      if (failed) throw Error('本地识别失败');
    },
    async finish() {

      if (!active || failed) return;
      const tail = pending; pending = new Uint8Array(0);
      enqueue(tail, true);
      await queue;
    },
    cancel() {

      active = false; pending = new Uint8Array(0);
      const closing = handle; handle = '';
      if (closing) queue.finally(() => backend.close(closing)).catch(() => {});
    }
  };
}
