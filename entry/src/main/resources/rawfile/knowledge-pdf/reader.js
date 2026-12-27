/* Local readers. Imported documents are data and never provide scripts or external URLs. */
import { openPpt, openPptx } from './presentation.js';
import { recognizeText, closeRecognizer } from './ocr.js';

const imageTypes = { png: 'image/png', jpg: 'image/jpeg', jpeg: 'image/jpeg', webp: 'image/webp' };
const maxOcrImages = 60;
let generation = 0;
let renderGeneration = 0;
let documentTask;
let activeDocument;
let renderTask;
let pageObserver;
const canvas = document.getElementById('page');
const slide = document.getElementById('slide');
const status = document.getElementById('status');

function boundedCanvas(width, height, target = document.createElement('canvas')) {
  const scale = Math.min(2.2, 1800 / Math.max(width, height));
  target.width = Math.max(1, Math.round(width * scale));
  target.height = Math.max(1, Math.round(height * scale));
  return target;
}

async function imageCanvas(blob, target) {
  const image = await createImageBitmap(blob);
  try {
    const result = boundedCanvas(image.width, image.height, target);
    const context = result.getContext('2d');
    context.fillStyle = '#fff';
    context.fillRect(0, 0, result.width, result.height);
    context.drawImage(image, 0, 0, result.width, result.height);
    return result;
  } finally {
    image.close();
  }
}

async function drawPdf(page, target, preview) {
  const initial = page.getViewport({ scale: 1 });
  boundedCanvas(initial.width, initial.height, target);
  const viewport = page.getViewport({ scale: target.width / initial.width });
  const task = page.render({ canvasContext: target.getContext('2d'), viewport,
    annotationMode: pdfjsLib.AnnotationMode.DISABLE, background: '#ffffff' });
  if (preview) renderTask = task;
  await task.promise;
  return target;
}

async function capturePage(doc, page) {
  if (!Number.isInteger(page) || page < 1 || page > doc.count) throw new Error('资料页码无效');
  let source;
  if (doc.kind === 'pdf') {
    const original = await doc.pdf.getPage(page);
    try { source = await drawPdf(original, document.createElement('canvas'), false); }
    finally { original.cleanup(); }
  } else if (doc.kind === 'image') {
    source = await imageCanvas(doc.blob);
  } else {
    const content = await doc.presentation.page(page);
    const preview = await content.preview();
    if (preview.querySelector('.slide-layout-notice')) throw new Error('无法渲染原始幻灯片');
    preview.style.width = '1200px';
    slide.replaceChildren(preview);
    try {
      await document.fonts.ready;
      source = await window.html2canvas(preview, {
        scale: 1, backgroundColor: '#ffffff', logging: false, windowWidth: 1240
      });
    } finally {
      preview.remove();
    }
  }
  if (!source.width || !source.height) throw new Error('无法渲染资料页面');
  const scale = Math.min(1, 1400 / Math.max(source.width, source.height));
  const result = document.createElement('canvas');
  result.width = Math.max(1, Math.round(source.width * scale));
  result.height = Math.max(1, Math.round(source.height * scale));
  const context = result.getContext('2d');
  context.drawImage(source, 0, 0, result.width, result.height);
  return result.toDataURL('image/jpeg', 0.83).split(',')[1];
}

async function showContinuous(doc, first, current) {
  const selected = Math.max(1, Math.min(Number(first) || 1, doc.count));
  let ratio = doc.presentation?.ratio || 4 / 3;
  if (doc.kind === 'pdf') {
    const viewport = (await doc.pdf.getPage(selected)).getViewport({ scale: 1 });
    ratio = viewport.width / viewport.height;
  }
  if (current !== generation) return;
  canvas.hidden = true;
  status.textContent = doc.count + ' 页';
  slide.replaceChildren();
  const pages = [];
  for (let number = 1; number <= doc.count; number++) {
    const section = document.createElement('section');
    section.className = 'document-page';
    section.dataset.page = String(number);
    const label = document.createElement('header');
    label.textContent = '第 ' + number + ' 页';
    const body = document.createElement('div');
    body.className = 'page-content';
    if (doc.kind === 'presentation') body.style.aspectRatio = String(ratio);
    else body.style.minHeight = 'min(' + (94 / ratio) + 'vw, ' + (960 / ratio) + 'px)';
    section.append(label, body);
    slide.append(section);
    pages.push({ number, body, near: false, ready: false });
  }
  const pending = new Set();
  let working = false;
  async function renderNearby() {
    if (working) return;
    working = true;
    try {
      while (current === generation && pending.size) {
        const page = pending.values().next().value;
        pending.delete(page);
        if (!page.near || page.ready) continue;
        const content = document.createDocumentFragment();
        try {
          if (doc.kind === 'pdf') {
            const source = await doc.pdf.getPage(page.number);
            const rendered = await drawPdf(source, document.createElement('canvas'), false);
            source.cleanup();
            content.append(rendered);
          } else {
            const source = await doc.presentation.page(page.number);
            content.append(await source.preview());
          }
        } catch (_) {
          content.replaceChildren(document.createTextNode('此页无法预览'));
        }
        if (current !== generation || !page.near) continue;
        page.body.style.minHeight = '';
        page.body.replaceChildren(content);
        page.ready = true;
      }
    } finally {
      working = false;
    }
  }
  pageObserver = new IntersectionObserver(entries => {
    if (current !== generation) return;
    for (const entry of entries) {
      const page = pages[Number(entry.target.dataset.page) - 1];
      page.near = entry.isIntersecting;
      if (page.near) pending.add(page);
      else if (page.ready) {
        if (doc.kind !== 'presentation') page.body.style.minHeight = page.body.offsetHeight + 'px';
        page.body.replaceChildren();
        page.ready = false;
      }
    }
    void renderNearby();
  }, { rootMargin: '65% 0px' });
  if (selected > 1) slide.children[selected - 1].scrollIntoView();
  for (const section of slide.children) pageObserver.observe(section);
}

window.showKnowledgePdfPage = async function(page) {
  const doc = activeDocument;
  if (!doc) return;
  const current = ++renderGeneration;
  if (renderTask) {
    renderTask.cancel();
    try { await renderTask.promise; } catch (_) {}
    renderTask = undefined;
  }
  if (current !== renderGeneration) return;
  const number = Math.max(1, Math.min(Number(page) || 1, doc.count));
  try {
    slide.replaceChildren();
    canvas.hidden = doc.kind === 'presentation';
    if (doc.kind === 'pdf') {
      const selected = await doc.pdf.getPage(number);
      if (current !== renderGeneration) return;
      await drawPdf(selected, canvas, true);
    } else if (doc.kind === 'image') {
      const image = await imageCanvas(doc.blob);
      if (current !== renderGeneration) return;
      canvas.width = image.width;
      canvas.height = image.height;
      canvas.getContext('2d').drawImage(image, 0, 0);
    } else {
      const contents = await doc.presentation.page(number);
      if (current !== renderGeneration) return;
      const preview = await contents.preview();
      if (current === renderGeneration) slide.append(preview);
    }
    if (current === renderGeneration) status.textContent = doc.kind === 'image' ? '原始图片' :
      '第 ' + number + ' / ' + doc.count + ' 页 · ' + (doc.kind === 'presentation' ? '幻灯片内容预览' : '本机原页');
  } catch (error) {
    if (current === renderGeneration) throw error;
  }
};

function combineText(text, recognized) {
  const existing = text.replace(/\s/g, '');
  const extra = recognized.split('\n').map(line => line.trim())
    .filter(line => line && !existing.includes(line.replace(/\s/g, '')));
  return [text, ...extra].filter(Boolean).join('\n');
}

window.openKnowledgePdf = async function(base64, page, token, format = 'pdf', extract = true, capture = false) {
  const current = ++generation;
  window.knowledgePdfResult = '';
  pageObserver?.disconnect();
  pageObserver = undefined;
  let ocrCount = 0;
  let warning = '';
  let ocrFailed = false;
  async function ocr(makeCanvas) {
    if (ocrFailed) return '';
    if (ocrCount >= maxOcrImages) {
      warning = '已保留原件，超过 60 页或张的图片未做文字识别。';
      return '';
    }
    ocrCount++;
    try { return await recognizeText(await makeCanvas()); }
    catch (_) {
      ocrFailed = true;
      warning = '本机图片文字识别未完成，已保留原件及可提取的文字。';
      return '';
    }
  }
  try {
    renderGeneration++;
    if (renderTask) renderTask.cancel();
    activeDocument = undefined;
    if (documentTask) await documentTask.destroy();
    documentTask = undefined;
    const bytes = Uint8Array.from(atob(base64), char => char.charCodeAt(0));
    if (!bytes.length || bytes.length > 20 * 1024 * 1024) throw new Error('资料为空或超过 20 MiB');
    let doc;
    if (format === 'pdf') {
      documentTask = pdfjsLib.getDocument({ data: bytes, isEvalSupported: false, useWorkerFetch: false, cMapUrl: './cmaps/',
        cMapPacked: true, standardFontDataUrl: './standard_fonts/', enableXfa: false, maxImageSize: 16000000 });
      const pdf = await documentTask.promise;
      if (pdf.numPages > 500) throw new Error('PDF 超过 500 页，请拆分后导入');
      doc = { kind: 'pdf', pdf, count: pdf.numPages };
    } else if (format === 'ppt' || format === 'pptx') {
      const presentation = format === 'pptx' ? await openPptx(bytes) : openPpt(bytes);
      doc = { kind: 'presentation', presentation, count: presentation.count };
    } else if (imageTypes[format]) {
      doc = { kind: 'image', blob: new Blob([bytes], { type: imageTypes[format] }), count: 1 };
    } else {
      throw new Error('不支持预览此格式');
    }
    if (capture) {
      const imageBase64 = await capturePage(doc, page);
      if (current !== generation) return;
      window.knowledgePdfResult = JSON.stringify({ pages: [], error: '', warning: '', imageBase64 });
      window.knowledgePdfResultToken = token;
      console.info('KNOWLEDGE_PDF_DONE:' + token);
      return;
    }
    const pages = [];
    let total = 0;
    if (extract) {
      for (let number = 1; number <= doc.count; number++) {
        if (current !== generation) return;
        let text = '';
        if (doc.kind === 'pdf') {
          const original = await doc.pdf.getPage(number);
          const contents = await original.getTextContent();
          text = contents.items.map(item => item.str + (item.hasEOL ? '\n' : ' ')).join('').trim();
          const { fnArray } = await original.getOperatorList();
          const ops = pdfjsLib.OPS;
          const rasterOps = [ops.paintImageXObject, ops.paintInlineImageXObject, ops.paintImageXObjectRepeat,
            ops.paintInlineImageXObjectGroup, ops.paintImageMaskXObject];
          if (!text || fnArray.some(op => rasterOps.includes(op))) {
            text = combineText(text, await ocr(() => drawPdf(original, document.createElement('canvas'), false)));
          }
          original.cleanup();
        } else if (doc.kind === 'image') {
          const image = await imageCanvas(doc.blob);
          text = await ocr(() => image);
        } else {
          const contents = await doc.presentation.page(number);
          text = contents.text;
          for await (const blob of contents.images()) {
            text = combineText(text, await ocr(() => imageCanvas(blob)));
            if (current !== generation) return;
          }
        }
        total += text.length;
        if (total > 2000000) throw new Error('资料正文超过 200 万字符，请拆分后导入');
        pages.push({ page: number, text });
      }
    }
    if (current !== generation) return;
    if (extract && !total && !warning) warning = '未识别到可检索文字，原件仍可查看。';
    activeDocument = doc;
    if (!extract && doc.kind !== 'image') {
      await showContinuous(doc, page, current);
    } else if (doc.kind === 'image' || format === 'pdf') {
      await window.showKnowledgePdfPage(page);
    }
    if (current !== generation) return;
    window.knowledgePdfResult = JSON.stringify({ pages, error: '', warning });
    window.knowledgePdfResultToken = token;
    console.info('KNOWLEDGE_PDF_DONE:' + token);
  } catch (error) {
    if (current !== generation) return;
    window.knowledgePdfResult = JSON.stringify({ pages: [], warning: '',
      error: error.name === 'PasswordException' ? '不支持加密 PDF，请解除密码后导入' : String(error.message || error) });
    window.knowledgePdfResultToken = token;
    console.info('KNOWLEDGE_PDF_DONE:' + token);
  } finally {
    if (extract && current === generation) await closeRecognizer();
  }
};
