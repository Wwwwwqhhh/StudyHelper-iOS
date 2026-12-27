let ready;
let worker;
export async function recognizeText(canvas) {
  if (!ready) ready = createRecognizer();
  const recognizer = await ready;
  const result = await recognizer.recognize(canvas);
  return result.data.text.trim();
}

export async function closeRecognizer() {
  if (ready) await ready.catch(() => {});
  if (worker) await worker.terminate();
  ready = undefined;
  worker = undefined;
}

async function createRecognizer() {
  const [{ default: tesseract }, assets] = await Promise.all([
    import('./vendor/tesseract.esm.min.js'), import('./vendor/ocr-assets.js')
  ]);
  const models = JSON.stringify({ chi_sim: assets.chi_sim, eng: assets.eng });
  const workerSource = `const offlineModels = ${models};
    self.fetch = async url => {
      const prefix = 'https://offline.invalid/tessdata/';
      const name = String(url).slice(prefix.length).split('.')[0];
      if ((name !== 'eng' && name !== 'chi_sim') || String(url) !== prefix + name + '.traineddata.gz') {
        throw new Error('No bundled OCR resource for ' + url);
      }
      return new Response(Uint8Array.from(atob(offlineModels[name]), char => char.charCodeAt(0)));
    };
`;
  const workerUrl = URL.createObjectURL(new Blob([workerSource, assets.worker], { type: 'text/javascript' }));
  const coreUrl = URL.createObjectURL(new Blob([assets.core], { type: 'text/javascript' }));
  let timer;
  let rejectInitialization;
  try {
    const initialization = new Promise((_, reject) => {
      rejectInitialization = reject;
      timer = setTimeout(() => reject(new Error('离线 OCR 启动超时')), 20000);
    });
    worker = await Promise.race([initialization, tesseract.createWorker('chi_sim+eng', 1, {
      workerPath: workerUrl, workerBlobURL: false, corePath: coreUrl + '#core.js',
      langPath: 'https://offline.invalid/tessdata', cacheMethod: 'none',
      errorHandler: error => rejectInitialization(new Error(String(error)))
    })]);
    return worker;
  } finally {
    clearTimeout(timer);
    URL.revokeObjectURL(workerUrl);
    URL.revokeObjectURL(coreUrl);
  }
}
