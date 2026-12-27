const MAX_SLIDES = 500;
const MAX_ENTRY_BYTES = 20 * 1024 * 1024;
const MAX_EXPANDED_BYTES = 100 * 1024 * 1024;
const RASTER_TYPES = { png: 'image/png', jpg: 'image/jpeg', jpeg: 'image/jpeg', webp: 'image/webp', gif: 'image/gif', bmp: 'image/bmp' };

function parseXml(bytes) {
  const text = new TextDecoder().decode(bytes);
  if (/<!DOCTYPE/i.test(text)) throw new Error('演示文稿包含不支持的 XML 文档类型');
  const xml = new DOMParser().parseFromString(text, 'application/xml');
  if (xml.getElementsByTagName('parsererror').length) throw new Error('演示文稿 XML 损坏');
  return xml;
}

function nodes(xml, localName) { return Array.from(xml?.getElementsByTagNameNS('*', localName) || []); }

function relationships(xml, part) {
  const entries = new Map();
  for (const item of nodes(xml, 'Relationship')) {
    const target = item.getAttribute('Target') || '';
    if (item.getAttribute('TargetMode') === 'External' || !target || /[:\\?#]/.test(target)) continue;
    const parts = (target.startsWith('/') ? target : '/' + part.slice(0, part.lastIndexOf('/') + 1) + target).split('/');
    const resolved = [];
    for (const name of parts) {
      if (name === '..') resolved.pop();
      else if (name && name !== '.') resolved.push(name);
    }
    const path = resolved.join('/');
    if (path.startsWith('ppt/')) entries.set(item.getAttribute('Id'), path);
  }
  return entries;
}

function relationId(node, name) {
  return Array.from(node.attributes).find(attribute => attribute.localName === name && attribute.namespaceURI?.endsWith('/relationships'))?.value;
}

export async function openPptx(bytes) {
  const zip = await JSZip.loadAsync(bytes);
  let expanded = 0;
  const accounted = new Map();
  function read(path, required = true) {
    const entry = zip.file(path);
    if (!entry) {
      if (required) throw new Error('演示文稿缺少 ' + path);
      return Promise.resolve(undefined);
    }
    return new Promise((resolve, reject) => {
      const stream = entry.internalStream('uint8array');
      const chunks = [];
      let size = 0;
      stream.on('data', chunk => {
        size += chunk.length;
        const previous = accounted.get(path) || 0;
        if (size > previous) {
          expanded += size - previous;
          accounted.set(path, size);
        }
        if (size > MAX_ENTRY_BYTES || expanded > MAX_EXPANDED_BYTES) {
          stream.pause();
          reject(new Error('演示文稿解压后过大，请拆分后导入'));
          return;
        }
        chunks.push(chunk);
      }).on('error', reject).on('end', () => {
        const contents = new Uint8Array(size);
        let offset = 0;
        for (const chunk of chunks) { contents.set(chunk, offset); offset += chunk.length; }
        resolve(contents);
      }).resume();
    });
  }
  const part = 'ppt/presentation.xml';
  const presentation = parseXml(await read(part));
  const slideSize = nodes(presentation, 'sldSz')[0];
  const size = { x: 0, y: 0, w: Number(slideSize?.getAttribute('cx')) || 9144000,
    h: Number(slideSize?.getAttribute('cy')) || 6858000, defaultText: nodes(presentation,'defaultTextStyle')[0] };
  const refs = relationships(parseXml(await read('ppt/_rels/presentation.xml.rels')), part);
  const slides = nodes(presentation, 'sldId').map(node => refs.get(relationId(node, 'id')));
  if (!slides.length || slides.some(path => !path?.startsWith('ppt/slides/'))) throw new Error('演示文稿没有有效幻灯片');
  if (slides.length > MAX_SLIDES) throw new Error('演示文稿超过 500 页');
  const slideCache = new Map();
  const partCache = new Map();
  async function loadPart(path) {
    if (!path) return undefined;
    if (!partCache.has(path)) {
      partCache.set(path, (async () => {
        const xml = parseXml(await read(path));
        const slash = path.lastIndexOf('/');
        const rels = await read(path.slice(0, slash + 1) + '_rels/' + path.slice(slash + 1) + '.rels', false);
        const links = rels ? parseXml(rels) : undefined;
        const refs = relationships(links, path);
        const linked = type => refs.get(nodes(links, 'Relationship').find(item =>
          item.getAttribute('Type')?.endsWith('/' + type))?.getAttribute('Id'));
        return { xml, refs, linked };
      })());
    }
    return partCache.get(path);
  }
  async function loadImage(path) {
    const mime = path && RASTER_TYPES[path.split('.').pop().toLowerCase()];
    if (!mime) return undefined;
    const image = await read(path, false);
    return image && new Blob([image], { type: mime });
  }
  return { count: slides.length, ratio: size.w / size.h, async page(number) {
    if (slideCache.has(number)) return slideCache.get(number);
    const slidePath = slides[number - 1];
    const slide = await loadPart(slidePath);
    const text = nodes(slide.xml, 'p').map(p => nodes(p, 't').map(node => node.textContent).join('')).filter(Boolean).join('\n');
    const images = Array.from(new Set(nodes(slide.xml, 'blip').map(node => slide.refs.get(relationId(node, 'embed')))))
      .filter(path => path && RASTER_TYPES[path.split('.').pop().toLowerCase()]);
    const content = { text, async *images() {
      for (const path of images) {
        const blob = await loadImage(path);
        if (blob) yield blob;
      }
    }, async preview() {
      const layout = await loadPart(slide.linked('slideLayout'));
      const master = await loadPart(layout?.linked('slideMaster'));
      const theme = await loadPart(master?.linked('theme') || layout?.linked('theme'));
      return renderPptxSlide([slide,layout,master,theme],size,
        (part, node) => loadImage(node && part.refs.get(relationId(node,'embed'))),text);
    } };
    slideCache.set(number, content);
    return content;
  } };
}

export function openPpt(bytes) {
  const compound = CFB.read(bytes, { type: 'array' });
  const stream = (name, required = true) => {
    const content = CFB.find(compound, '/' + name)?.content;
    if (!content && !required) return new Uint8Array();
    if (!content) throw new Error('旧版 PPT 缺少 ' + name);
    return Uint8Array.from(content);
  };
  const user = new DataView(stream('Current User').buffer);
  const data = stream('PowerPoint Document');
  const view = new DataView(data.buffer);
  const pictures = stream('Pictures', false);
  const picturesView = new DataView(pictures.buffer);
  const record = (offset, limit = data.length, source = view) => {
    if (!Number.isInteger(offset) || offset < 0 || offset + 8 > limit) throw new Error('旧版 PPT 记录无效');
    const flags = source.getUint16(offset, true);
    const start = offset + 8;
    const end = start + source.getUint32(offset + 4, true);
    if (end > limit) throw new Error('旧版 PPT 记录不完整');
    return { type: source.getUint16(offset + 2, true), version: flags & 15, instance: flags >>> 4, start, end };
  };
  function* children(item) {
    for (let offset = item.start; offset < item.end;) {
      const child = record(offset, item.end);
      yield child;
      offset = child.end;
    }
  }
  const records = new Map();
  let documentId;
  for (let offset = user.getUint32(16, true), edits = 0; offset !== 0; edits++) {
    const edit = record(offset);
    if (edits > 1000 || edit.type !== 4085 || edit.end - edit.start < 28) throw new Error('旧版 PPT 编辑记录无效');
    if (edit.end - edit.start >= 32) throw new Error('不支持加密 PPT，请先解除密码');
    documentId ??= view.getUint32(edit.start + 16, true);
    const directory = record(view.getUint32(edit.start + 12, true));
    if (directory.type !== 6002 && directory.type !== 6001) throw new Error('旧版 PPT 目录无效');
    for (let pos = directory.start; pos < directory.end;) {
      if (pos + 4 > directory.end) throw new Error('旧版 PPT 目录不完整');
      const range = view.getUint32(pos, true);
      const start = range & 0xfffff;
      const count = range >>> 20;
      pos += 4;
      if (!count || pos + count * 4 > directory.end) throw new Error('旧版 PPT 目录范围无效');
      for (let index = 0; index < count; index++, pos += 4) {
        if (!records.has(start + index)) records.set(start + index, view.getUint32(pos, true));
      }
    }
    const previous = view.getUint32(edit.start + 8, true);
    if (previous >= offset) throw new Error('旧版 PPT 编辑记录循环');
    offset = previous;
  }
  const root = record(records.get(documentId));
  const documentRecords = Array.from(children(root));
  const dimensions = documentRecords.find(item => item.type === 1001 && item.end - item.start >= 8);
  const width = dimensions ? view.getInt32(dimensions.start, true) : 5760;
  const height = dimensions ? view.getInt32(dimensions.start + 4, true) : 4320;
  // MS-PPT 2.4.14.3 uses instance 0 for presentation slides.
  const list = documentRecords.find(item => item.type === 4080 && item.instance === 0);
  if (!list) throw new Error('旧版 PPT 没有可读取的幻灯片');
  const slides = [];
  let current;
  const decode = item => {
    const segment = data.subarray(item.start, item.end);
    if (item.type === 4000) return new TextDecoder('utf-16le').decode(segment);
    return Array.from(segment, byte => String.fromCharCode(byte)).join('');
  };
  const drawing = documentRecords.find(item => item.type === 1035);
  const group = drawing && Array.from(children(drawing)).find(item => item.type === 0xf000);
  const pictureStore = group && Array.from(children(group)).find(item => item.type === 0xf001);
  const pictureEntries = pictureStore ? Array.from(children(pictureStore)) : [];
  function pictureBlob(index) {
    const entry = pictureEntries[index - 1];
    if (entry?.type !== 0xf007 || entry.end - entry.start < 36) return undefined;
    const embedded = entry.start + 36 + view.getUint8(entry.start + 33);
    const delayed = view.getUint32(entry.start + 28, true);
    const local = embedded + 8 <= entry.end;
    if (!local && delayed + 8 > pictures.length) return undefined;
    const blip = local ? record(embedded, entry.end) : record(delayed, pictures.length, picturesView);
    const png = blip.type === 0xf01e && [0x6e0, 0x6e1].includes(blip.instance);
    const jpeg = blip.type === 0xf01d && [0x46a, 0x46b, 0x6e2, 0x6e3].includes(blip.instance);
    if (!png && !jpeg) return undefined;
    const payload = blip.start + ([0x6e1, 0x46b, 0x6e3].includes(blip.instance) ? 33 : 17);
    if (payload >= blip.end) return undefined;
    return new Blob([(local ? data : pictures).subarray(payload, blip.end)], { type: png ? 'image/png' : 'image/jpeg' });
  }
  function readSlide(item, contents, depth = 0) {
    if (depth > 64) throw new Error('旧版 PPT 嵌套结构过深');
    for (const child of children(item)) {
      if (child.type === 4000 || child.type === 4008) contents.lines.push(decode(child));
      else if (child.type === 0xf00b) {
        for (let index = 0; index < child.instance; index++) {
          const field = child.start + index * 6;
          if (field + 6 > child.end) break;
          const property = view.getUint16(field, true);
          if ((property & 0xc000) !== 0x4000) continue;
          if ([0x0104, 0x0186].includes(property & 0x3fff)) contents.pictures.add(view.getUint32(field + 2, true));
        }
      } else if (child.version === 15 || child.type === 0xf00d) readSlide(child, contents, depth + 1);
    }
  }
  for (const item of children(list)) {
    if (item.type === 1011) {
      if (slides.length >= MAX_SLIDES || item.end - item.start < 4) throw new Error('旧版 PPT 页数或内容超限');
      current = { lines: [], pictures: new Set(), outline: [], slide: undefined };
      slides.push(current);
      const position = records.get(view.getUint32(item.start, true));
      if (position !== undefined) { current.slide = record(position); readSlide(current.slide, current); }
    } else if (current && item.type === 3999) current.outline.push({ type: view.getUint32(item.start, true), text: '' });
    else if (current && (item.type === 4000 || item.type === 4008)) {
      const text = decode(item);
      current.lines.push(text);
      if (current.outline.length) current.outline[current.outline.length - 1].text += text;
    }
  }
  if (!slides.length) throw new Error('旧版 PPT 没有有效幻灯片');
  async function drawLegacy(item, outline, host, depth = 0) {
    if (!item || depth > 64) return;
    for (const shape of children(item)) {
      if (shape.type !== 0xf004) {
        if (shape.version === 15 || shape.type === 1036) await drawLegacy(shape,outline,host,depth+1);
        continue;
      }
      const records = Array.from(children(shape));
      const anchor = records.find(record => record.type === 0xf010 && [8,16].includes(record.end-record.start));
      if (!anchor) continue;
      const step = (anchor.end-anchor.start)/4;
      const coord = index => step === 2 ? view.getInt16(anchor.start+index*step,true) : view.getInt32(anchor.start+index*step,true);
      const [top,left,right,bottom] = [0,1,2,3].map(coord);
      if (right <= left || bottom <= top) continue;
      const div = document.createElement('div');
      div.className = 'slide-object';
      Object.assign(div.style,{position:'absolute',left:`${100*left/width}%`,top:`${100*top/height}%`,
        width:`${100*(right-left)/width}%`,height:`${100*(bottom-top)/height}%`});
      const pictures = {lines:[],pictures:new Set()};
      readSlide(shape,pictures);
      for (const index of pictures.pictures) {
        const blob = pictureBlob(index);
        if (blob) try {
          const image = await drawSlideImage(blob);
          if (image) div.append(image);
        } catch (_) { /* Continue with other slide objects. */ }
      }
      const textbox = records.find(record => record.type === 0xf00d);
      if (textbox) {
        const textRecords = Array.from(children(textbox));
        const reference = textRecords.find(record => record.type === 3998 && record.end-record.start >= 4);
        const entry = reference && outline[view.getUint32(reference.start,true)];
        const title = textRecords.find(record => record.type === 3999 && record.end-record.start >= 4);
        const type = entry?.type ?? (title && view.getUint32(title.start,true));
        const text = entry?.text || pictures.lines.join('\n');
        if (text) {
          const box = document.createElement('div');
          box.className = 'slide-text';
          box.style.whiteSpace = 'pre-wrap';
          box.style.fontSize = `${100*8*([0,6].includes(type)?32:18)/width}cqw`;
          box.textContent = text.replace(/[\r\v]/g,'\n');
          div.append(box);
        }
      }
      if (div.childNodes.length) host.append(div);
    }
  }
  return { count: slides.length, ratio: width/height, async page(number) {
    const contents = slides[number - 1];
    return { text: Array.from(new Set(contents.lines.map(line => line.replace(/[\r\v]/g, '\n').trim()).filter(Boolean))).join('\n'),
      async *images() {
        for (const index of contents.pictures) {
          const blob = pictureBlob(index);
          if (blob) yield blob;
        }
      }, async preview() {
        const canvas = document.createElement('div');
        canvas.className = 'slide-canvas';
        canvas.style.aspectRatio = `${width}/${height}`;
        canvas.style.background = '#fff';
        await drawLegacy(contents.slide,contents.outline,canvas);
        if (!canvas.childNodes.length) {
          const note = document.createElement('div');
          note.className = 'slide-layout-notice';
          note.textContent = '此页旧版 PPT 版式无法预览，可转换为 PPTX 后重新导入。';
          canvas.append(note);
        }
        return canvas;
      } };
  } };
}
import { drawSlideImage, renderPptxSlide } from './slide-layout.js';
