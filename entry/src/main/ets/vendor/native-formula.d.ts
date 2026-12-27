export interface FormulaShape {
  kind: string;
  sx: number;
  sy: number;
  tx: number;
  ty: number;
  path?: string;
  text?: string;
  x?: number;
  y?: number;
  width?: number;
  height?: number;
  fill?: boolean;
  strokeWidth?: number;
  clip?: FormulaViewport;
}

export interface FormulaViewport {
  x: number;
  y: number;
  width: number;
  height: number;
}

export interface FormulaLayout extends FormulaViewport {
  shapes: FormulaShape[];
}

export declare function layoutFormula(source: string, display: boolean): FormulaLayout | null;
