const EMU_PER_POINT = 12700;
const NS = 'http://www.w3.org/2000/svg';
const child = (element, name) => Array.from(element?.children || []).find(node => node.localName === name);
const all = (element, name) => Array.from(element?.getElementsByTagNameNS('*', name) || []);
const attr = (element, name) => element?.getAttribute(name) ?? undefined;
const value = (element, name, fallback = 0) => {
  const number = Number(attr(element, name));
  return Number.isFinite(number) ? number : fallback;
};
const percent = (value, span) => `${100 * value / span}%`;

function area(transform, start = 'off', size = 'ext') {
  const point = child(transform, start);
  const extent = child(transform, size);
  if (!point || !extent) return undefined;
  return { x: value(point, 'x'), y: value(point, 'y'), w: value(extent, 'cx'), h: value(extent, 'cy') };
}

function position(node, box, frame, transform) {
  const flip = key => ['1', 'true'].includes(attr(transform, key)) ? -1 : 1;
  Object.assign(node.style, {
    position: 'absolute', left: percent(box.x - frame.x, frame.w), top: percent(box.y - frame.y, frame.h),
    width: percent(Math.max(0, box.w), frame.w), height: percent(Math.max(0, box.h), frame.h),
    transform: `rotate(${value(transform, 'rot') / 60000}deg) scale(${flip('flipH')}, ${flip('flipV')})`
  });
}

function color(element, context) {
  const node = element?.firstElementChild;
  const fallback = { dk1: '000000', lt1: 'FFFFFF', dk2: '1F497D', lt2: 'EEECE1' };
  let hex;
  if (node?.localName === 'schemeClr') {
    const name = attr(node, 'val');
    const key = attr(context.colorMap, name) || ({tx1:'dk1',bg1:'lt1',tx2:'dk2',bg2:'lt2'})[name] || name;
    const scheme = child(context.colors, key)?.firstElementChild;
    hex = attr(scheme, 'lastClr') || attr(scheme, 'val') || fallback[key];
  } else if (node?.localName === 'srgbClr') hex = attr(node, 'val');
  else if (node?.localName === 'sysClr') hex = attr(node, 'lastClr');
  if (!/^[a-f0-9]{6}$/i.test(hex || '')) return undefined;
  const tint = child(node, 'tint');
  const shade = child(node, 'shade');
  const alpha = Math.min(1, Math.max(0, value(child(node, 'alpha'), 'val', 100000) / 100000));
  const channels = [0, 2, 4].map(offset => {
    let channel = parseInt(hex.slice(offset, offset + 2), 16);
    if (tint) channel += (255 - channel) * value(tint, 'val') / 100000;
    if (shade) channel *= value(shade, 'val') / 100000;
    return Math.round(Math.min(255, Math.max(0, channel)));
  });
  return `rgba(${channels.join(',')},${alpha})`;
}

function paint(element, context) {
  if (child(element, 'noFill')) return 'transparent';
  const flat = color(child(element, 'solidFill'), context);
  if (flat) return flat;
  const gradient = child(element, 'gradFill');
  const stops = all(gradient, 'gs').map(stop => {
    const shade = color(stop, context);
    return shade && `${shade} ${value(stop, 'pos') / 1000}%`;
  }).filter(Boolean);
  return stops.length > 1 ? `linear-gradient(${90 + value(child(gradient, 'lin'), 'ang') / 60000}deg,${stops.join(',')})` : stops[0]?.split(' ')[0];
}

function drawText(element, bodies, context) {
  const content = bodies[0];
  if (!content) return;
  const props = bodies.map(body => child(body, 'bodyPr')).filter(Boolean);
  const read = name => props.map(prop => attr(prop, name)).find(item => item !== undefined);
  const units = n => `${100 * n / context.width}cqw`;
  const anchor = read('anchor');
  const inset = (name, fallback) => units(read(name) === undefined ? fallback : Number(read(name)));
  const text = document.createElement('div');
  text.className = 'slide-text';
  Object.assign(text.style, { padding: `${inset('tIns', 45720)} ${inset('rIns', 91440)} ${inset('bIns', 45720)} ${inset('lIns', 91440)}`,
    justifyContent: anchor === 'ctr' ? 'center' : anchor === 'b' ? 'flex-end' : 'flex-start' });
  const fit = props.map(prop => child(prop, 'normAutofit')).find(Boolean);
  const reduction = value(fit, 'fontScale', 100000) / 100000;
  for (const paragraph of Array.from(content.children).filter(item => item.localName === 'p')) {
    const line = document.createElement('div');
    const settings = child(paragraph, 'pPr');
    const level = Math.max(0, Math.min(8, value(settings, 'lvl')));
    const styles = bodies.map(body => child(child(body, 'lstStyle'), `lvl${level + 1}pPr`)).concat(
      bodies.slice(1).map(body => child(child(body, 'p'), 'pPr')), child(context.textStyle, `lvl${level + 1}pPr`),
      child(context.defaultText, `lvl${level + 1}pPr`)).filter(Boolean);
    const pProps = [settings, ...styles].filter(Boolean);
    const firstAttr = name => pProps.map(prop => attr(prop, name)).find(item => item !== undefined);
    const firstChild = name => pProps.map(prop => child(prop, name)).find(Boolean);
    const defaultRuns = pProps.map(prop => child(prop, 'defRPr')).filter(Boolean);
    const alignment = ({ctr:'center',r:'right',just:'justify',dist:'justify'})[firstAttr('algn')] || 'left';
    Object.assign(line.style, { textAlign: alignment, marginLeft: units(Number(firstAttr('marL') || 0)),
      marginRight: units(Number(firstAttr('marR') || 0)), textIndent: units(Number(firstAttr('indent') || 0)),
      whiteSpace: read('wrap') === 'none' ? 'pre' : 'pre-wrap' });
    const spacing = firstChild('lnSpc');
    line.style.lineHeight = child(spacing, 'spcPts') ? units(value(child(spacing, 'spcPts'), 'val') * EMU_PER_POINT / 100)
      : String(value(child(spacing, 'spcPct'), 'val', 115000) / 100000);
    for (const [name, property] of [['spcBef','marginTop'],['spcAft','marginBottom']]) {
      const points = child(firstChild(name), 'spcPts');
      if (points) line.style[property] = units(value(points, 'val') * EMU_PER_POINT / 100);
    }
    const bullet = pProps.map(prop => Array.from(prop.children).find(node => ['buChar','buAutoNum','buNone'].includes(node.localName))).find(Boolean);
    if (bullet?.localName === 'buChar') line.append((attr(bullet,'char') || '•') + ' ');
    else if (bullet?.localName === 'buAutoNum') line.append(`${value(bullet,'startAt',1)}. `);
    function applyRunStyle(span, run) {
      const options = [run, ...defaultRuns].filter(Boolean);
      const setting = name => options.map(option => attr(option, name)).find(item => item !== undefined);
      const isSet = name => ['1','true'].includes(setting(name));
      const size = Number(setting('sz') || 1800) * EMU_PER_POINT * reduction / 100;
      const typeface = options.map(option => attr(child(option,'latin'),'typeface')).find(Boolean);
      const family = typeface?.startsWith('+mj') ? context.majorFont : typeface?.startsWith('+mn') ? context.minorFont : typeface;
      span.style.fontSize = units(size);
      span.style.fontFamily = family ? `"${family.replaceAll('"','')}", sans-serif` : 'sans-serif';
      span.style.color = options.map(option => color(child(option,'solidFill'),context)).find(Boolean) || context.textColor;
      span.style.fontWeight = isSet('b') ? 'bold' : 'normal';
      span.style.fontStyle = isSet('i') ? 'italic' : 'normal';
      span.style.textDecoration = setting('u') && setting('u') !== 'none' ? 'underline' : 'none';
      const baseline = Number(setting('baseline')) || 0;
      if (baseline) span.style.verticalAlign = `${baseline / 1000}%`;
    }
    applyRunStyle(line, child(paragraph, 'endParaRPr') || child(Array.from(paragraph.children).find(item => item.localName === 'r'), 'rPr'));
    for (const item of paragraph.children) {
      if (item.localName === 'br') line.append(document.createElement('br'));
      else if (['r','fld'].includes(item.localName)) {
        const span = document.createElement('span');
        applyRunStyle(span, child(item, 'rPr'));
        span.textContent = child(item,'t')?.textContent || '';
        line.append(span);
      }
    }
    if (!line.childNodes.length) line.append(document.createElement('br'));
    text.append(line);
  }
  element.append(text);
}

function trees(xml) { return child(child(xml?.documentElement, 'cSld'), 'spTree'); }
function placeholder(shape) { return all(shape, 'ph')[0]; }
function inherited(shape, tree, matchType) {
  const ph = placeholder(shape);
  if (!ph || !tree) return undefined;
  const placeholders = Array.from(tree.children).filter(item => placeholder(item));
  return placeholders.find(item => matchType ? (attr(placeholder(item),'type') || 'obj') === (attr(ph,'type') || 'obj') :
    (attr(placeholder(item),'idx') || '0') === (attr(ph,'idx') || '0'));
}

export async function drawSlideImage(blob, crop) {
  const bitmap = await createImageBitmap(blob);
  try {
    const left = bitmap.width * value(crop, 'l') / 100000;
    const top = bitmap.height * value(crop, 't') / 100000;
    const width = bitmap.width - left - bitmap.width * value(crop, 'r') / 100000;
    const height = bitmap.height - top - bitmap.height * value(crop, 'b') / 100000;
    if (width <= 0 || height <= 0) return undefined;
    const canvas = document.createElement('canvas');
    const scale = Math.min(1, 1600 / Math.max(width, height));
    canvas.width = Math.max(1, Math.round(width * scale));
    canvas.height = Math.max(1, Math.round(height * scale));
    canvas.getContext('2d').drawImage(bitmap, left, top, width, height, 0, 0, canvas.width, canvas.height);
    return canvas;
  } finally {
    bitmap.close();
  }
}

function drawLine(element, stroke, context) {
  const svg = document.createElementNS(NS, 'svg');
  svg.setAttribute('viewBox','0 0 100 100');
  svg.setAttribute('preserveAspectRatio','none');
  const line = document.createElementNS(NS,'line');
  for (const [key,n] of Object.entries({x1:'0',y1:'0',x2:'100',y2:'100'})) line.setAttribute(key,n);
  line.setAttribute('stroke', color(child(stroke,'solidFill'),context) || '#26382f');
  line.setAttribute('stroke-width', '1.5');
  line.setAttribute('vector-effect','non-scaling-stroke');
  svg.append(line);
  element.append(svg);
}

export async function renderPptxSlide(parts, size, imageFor, fallbackText) {
  const [slide, layout, master, theme] = parts;
  const [slideTree, layoutTree, masterTree] = [slide, layout, master].map(part => trees(part?.xml));
  const scheme = all(theme?.xml, 'fontScheme')[0];
  const context = { width: size.w, colors: all(theme?.xml,'clrScheme')[0],
    colorMap: all(slide.xml,'overrideClrMapping')[0] || all(layout?.xml,'overrideClrMapping')[0] || all(master?.xml,'clrMap')[0],
    majorFont: attr(child(child(scheme,'majorFont'),'latin'),'typeface'),
    minorFont: attr(child(child(scheme,'minorFont'),'latin'),'typeface'),
    defaultText: size.defaultText, textColor: '#202020' };
  context.textColor = color(child(context.colors, attr(context.colorMap, 'tx1') || 'dk1'),context) || context.textColor;
  const canvas = document.createElement('div');
  canvas.className = 'slide-canvas';
  canvas.style.aspectRatio = `${size.w} / ${size.h}`;
  const bg = [slide,layout,master].map(part => all(part?.xml,'bg')[0]).find(Boolean);
  canvas.style.background = paint(child(bg,'bgPr'),context) || color(child(bg,'bgRef'),context) || '#fff';
  let painted = 0;
  async function draw(tree, part, frame, host, decorate = false, depth = 0) {
    if (!tree || depth > 32) return;
    for (const shape of tree.children) {
      const type = shape.localName;
      if (!['sp','pic','cxnSp','grpSp','graphicFrame'].includes(type)) continue;
      const ph = placeholder(shape);
      if ((decorate && ph) || all(shape, 'cNvPr')[0]?.getAttribute('hidden') === '1') continue;
      const layoutShape = part === slide ? inherited(shape,layoutTree,false) : undefined;
      const masterShape = inherited(layoutShape || shape,masterTree,true);
      const properties = [shape,layoutShape,masterShape].map(node => child(node,type === 'grpSp'?'grpSpPr':'spPr'));
      const transform = properties.map(node => child(node,'xfrm')).find(node => area(node)) || child(shape,'xfrm');
      const box = area(transform);
      if (!box || (box.w <= 0 && box.h <= 0)) continue;
      if (type === 'cxnSp') { box.w = Math.max(1,box.w); box.h = Math.max(1,box.h); }
      const element = document.createElement('div');
      element.className = 'slide-object';
      position(element,box,frame,transform);
      if (type === 'grpSp') {
        const childFrame = area(transform,'chOff','chExt');
        if (childFrame?.w > 0 && childFrame.h > 0) await draw(shape,part,childFrame,element,decorate,depth+1);
      } else if (type === 'pic') {
        const fill = child(shape,'blipFill');
        const blob = await imageFor(part,all(fill,'blip')[0]);
        if (blob) {
          try {
            const image = await drawSlideImage(blob,child(fill,'srcRect'));
            if (image) element.append(image);
          } catch (_) { /* Unsupported bitmap encodings must not hide other objects. */ }
        }
      } else if (type === 'cxnSp') {
        drawLine(element,properties.map(node=>child(node,'ln')).find(Boolean),context);
      } else {
        const fill = properties.map(node => paint(node,context)).find(Boolean);
        if (fill) element.style.background = fill;
        const preset = properties.map(node=>attr(child(node,'prstGeom'),'prst')).find(Boolean);
        if (preset === 'roundRect') element.style.borderRadius = 'min(9cqw, 12%)';
        if (preset === 'ellipse') element.style.borderRadius = '50%';
        const stroke = properties.map(node=>child(node,'ln')).find(Boolean);
        const strokeColor = color(child(stroke,'solidFill'),context);
        if (strokeColor) element.style.border = `${value(stroke,'w',12700)*100/size.w}cqw solid ${strokeColor}`;
        const phType = attr(ph,'type') || attr(placeholder(layoutShape),'type');
        const textStyles = all(master?.xml,'txStyles')[0];
        const styleName = ['title','ctrTitle'].includes(phType) ? 'titleStyle' : phType ? 'bodyStyle' : 'otherStyle';
        drawText(element,[child(shape,'txBody'),child(layoutShape,'txBody'),child(masterShape,'txBody')],
          {...context,textStyle:child(textStyles,styleName)});
        if (type === 'graphicFrame') {
          const table = all(shape, 'tbl')[0];
          if (table) {
            const grid = document.createElement('table');
            grid.className = 'slide-table';
            for (const row of all(table, 'tr')) {
              const tr = grid.insertRow();
              for (const cell of Array.from(row.children).filter(item => item.localName === 'tc')) {
                const td = tr.insertCell();
                const cellFill = paint(child(cell,'tcPr'),context);
                if (cellFill) td.style.background = cellFill;
                drawText(td,[child(cell,'txBody')],context);
              }
            }
            element.append(grid);
          }
        }
      }
      if (element.childNodes.length || element.style.background || element.style.border) {
        host.append(element);
        if (!decorate) painted++;
      }
    }
  }
  if (attr(slide.xml.documentElement,'showMasterSp') !== '0' && attr(layout?.xml.documentElement,'showMasterSp') !== '0')
    await draw(masterTree,master,size,canvas,true);
  await draw(layoutTree,layout,size,canvas,true);
  await draw(slideTree,slide,size,canvas);
  if (!painted && fallbackText) {
    const notice = document.createElement('div');
    notice.className = 'slide-layout-notice';
    notice.textContent = '此页缺少可用的幻灯片定位信息';
    canvas.append(notice);
  }
  return canvas;
}
