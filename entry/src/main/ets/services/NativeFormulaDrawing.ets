
import image from '@ohos.multimedia.image';
import { FormulaLayout } from '../vendor/native-formula';
import { StudyColors } from '../theme/StudyTheme';

export interface FormulaDrawing {
  pixelMap: image.PixelMap;
  width: number;
  height: number;
}

const drawingCache: Map<string, FormulaDrawing | null> = new Map();

export function formulaDrawingKey(formula: string, display: boolean): string {
  return (display ? 'display:' : 'inline:') + formula;
}

function paintFormula(layout: FormulaLayout, display: boolean, density: number): FormulaDrawing {
  const scale: number = Math.min(display ? 0.017 : 0.015, 950 / layout.width,
    (display ? 100 : 48) / layout.height);
  const width: number = Math.ceil(layout.width * scale) + 4;
  const height: number = Math.ceil(layout.height * scale) + 4;
  const canvas: OffscreenCanvas = new OffscreenCanvas(width, height);
  const ctx: OffscreenCanvasRenderingContext2D = canvas.getContext('2d', new RenderingContextSettings(true));
  ctx.translate(2 - layout.x * scale, 2 - layout.y * scale);
  ctx.scale(scale, scale);
  ctx.fillStyle = StudyColors.ink;
  ctx.strokeStyle = StudyColors.ink;
  ctx.font = '1000vp sans-serif';
  for (const shape of layout.shapes) {
    ctx.save();
    if (shape.clip !== undefined) {
      ctx.beginPath();
      ctx.rect(shape.clip.x, shape.clip.y, shape.clip.width, shape.clip.height);
      ctx.clip();
    }
    ctx.transform(shape.sx, 0, 0, shape.sy, shape.tx, shape.ty);
    if (shape.kind === 'path' && shape.path !== undefined) {

      ctx.scale(density, density);
      ctx.fill(new Path2D(shape.path));
    } else if (shape.kind === 'rect') {
      const x: number = shape.x ?? 0;
      const y: number = shape.y ?? 0;
      const width: number = shape.width ?? 0;
      const height: number = shape.height ?? 0;
      if (shape.fill !== false) ctx.fillRect(x, y, width, height);
      if ((shape.strokeWidth ?? 0) > 0) {
        ctx.lineWidth = shape.strokeWidth ?? 0;
        ctx.strokeRect(x, y, width, height);
      }
    } else if (shape.kind === 'text' && shape.text !== undefined) {
      ctx.fillText(shape.text, shape.x ?? 0, shape.y ?? 0);
    }
    ctx.restore();
  }
  return { pixelMap: ctx.getPixelMap(0, 0, width, height), width: width, height: height };
}

export async function drawChatFormula(source: string, display: boolean, density: number): Promise<FormulaDrawing | null> {
  const key: string = density.toString() + ':' + formulaDrawingKey(source, display);
  const cached: FormulaDrawing | null | undefined = drawingCache.get(key);
  if (cached !== undefined) {
    drawingCache.delete(key);
    drawingCache.set(key, cached);
    return cached;
  }

  let drawing: FormulaDrawing | null = null;
  try {
    const engine = await import('../vendor/native-formula.js');
    const existing: FormulaDrawing | null | undefined = drawingCache.get(key);
    if (existing !== undefined) return existing;
    const layout: FormulaLayout | null = engine.layoutFormula(source, display);
    if (layout !== null) drawing = paintFormula(layout, display, density);
  } catch {

  }
  drawingCache.set(key, drawing);
  if (drawingCache.size > 48) {

    const oldest = drawingCache.keys().next();
    if (!oldest.done) drawingCache.delete(oldest.value);
  }
  return drawing;
}
