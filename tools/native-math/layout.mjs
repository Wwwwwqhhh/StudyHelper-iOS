import { mathjax } from 'mathjax-full/js/mathjax.js';
import { TeX } from 'mathjax-full/js/input/tex.js';
import { SVG } from 'mathjax-full/js/output/svg.js';
import { liteAdaptor } from 'mathjax-full/js/adaptors/liteAdaptor.js';
import { RegisterHTMLHandler } from 'mathjax-full/js/handlers/html.js';
import 'mathjax-full/js/input/tex/ams/AmsConfiguration.js';

const adaptor = liteAdaptor();
RegisterHTMLHandler(adaptor);
const tex = new TeX({ packages: ['base', 'ams'], maxBuffer: 4096, maxMacros: 500 });
const document = mathjax.document('', { InputJax: tex, OutputJax: new SVG({ fontCache: 'none' }) });

function numericList(value) {
  return value.trim().split(/[\s,]+/).map(Number);
}

function applyTransform(parent, value) {
  let { sx, sy, tx, ty } = parent;
  if (value) {
    const transforms = value.matchAll(/(translate|scale)\(([^()]*)\)/g);
    if (value.replace(/(?:translate|scale)\([^()]*\)/g, '').trim()) throw new Error('Unsupported transform');
    for (const [, kind, args] of transforms) {
      const [x, y] = numericList(args);
      if (!Number.isFinite(x) || (y !== undefined && !Number.isFinite(y))) throw new Error('Invalid transform');
      if (kind === 'translate') { tx += sx * x; ty += sy * (y ?? 0); }
      else { sx *= x; sy *= y ?? x; }
    }
  }
  return { sx, sy, tx, ty };
}

export function layoutFormula(source, display) {
  if (!source.trim() || source.length > 1024) return null;
  try {
    tex.reset();
    const svg = adaptor.firstChild(document.convert(source, { display }));
    if (adaptor.kind(svg) !== 'svg') return null;
    const viewBox = numericList(adaptor.getAttribute(svg, 'viewBox') || '');
    if (viewBox.length !== 4 || !viewBox.every(Number.isFinite)) return null;
    const [x, y, width, height] = viewBox;
    if (width <= 0 || height <= 0) return null;
    const shapes = [];
    function visit(node, parent, clip) {
      if (adaptor.getAttribute(node, 'data-mml-node') === 'merror') throw new Error('Invalid formula');
      const matrix = applyTransform(parent, adaptor.getAttribute(node, 'transform'));
      const kind = adaptor.kind(node);
      if (kind === 'g') {
        adaptor.childNodes(node).forEach(child => visit(child, matrix, clip));
        return;
      }
      const number = name => Number(adaptor.getAttribute(node, name) ?? 0);
      if (kind === 'svg') {
        // MathJax uses a clipped viewport to stretch delimiters such as \left| ... \right|.
        const x = number('x'), y = number('y'), width = number('width'), height = number('height');
        const box = numericList(adaptor.getAttribute(node, 'viewBox') || '');
        if (!box.every(Number.isFinite) || box.length !== 4 || width !== box[2] || height !== box[3] || clip) {
          throw new Error('Unsupported delimiter viewport');
        }
        const viewport = { x: matrix.tx + Math.min(x * matrix.sx, (x + width) * matrix.sx),
          y: matrix.ty + Math.min(y * matrix.sy, (y + height) * matrix.sy),
          width: Math.abs(width * matrix.sx), height: Math.abs(height * matrix.sy) };
        const offset = { ...matrix, tx: matrix.tx + (x - box[0]) * matrix.sx,
          ty: matrix.ty + (y - box[1]) * matrix.sy };
        adaptor.childNodes(node).forEach(child => visit(child, offset, viewport));
        return;
      }
      if (shapes.length >= 512) throw new Error('Formula is too detailed');
      if (kind === 'path') shapes.push({ ...matrix, kind, clip, path: adaptor.getAttribute(node, 'd') || '' });
      else if (kind === 'rect') shapes.push({ ...matrix, kind, clip, x: number('x'), y: number('y'),
        width: number('width'), height: number('height'), fill: adaptor.getAttribute(node, 'fill') !== 'none',
        strokeWidth: adaptor.getAttribute(node, 'stroke') === 'none' ? 0 : number('stroke-width') });
      else if (kind === 'text') shapes.push({ ...matrix, kind, text: adaptor.textContent(node), x: number('x'), y: number('y') });
      else throw new Error('Unsupported formula glyph');
    }
    adaptor.childNodes(svg).forEach(node => visit(node, { sx: 1, sy: 1, tx: 0, ty: 0 }));
    return shapes.length ? { x, y, width, height, shapes } : null;
  } catch {
    return null;
  }
}
