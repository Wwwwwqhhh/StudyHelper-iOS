
export interface MarkdownRun {
  text: string;
  bold: boolean;
  italic: boolean;
  strike: boolean;
  code: boolean;
  link: boolean;
  url?: string;
  formula?: string;
  displayFormula?: boolean;
}

export interface MarkdownCell {
  runs: MarkdownRun[];
  heading: boolean;
}

export interface MarkdownBlock {
  kind: string;
  runs: MarkdownRun[];
  rows: MarkdownCell[][];
  code: string;
  marker: string;
  depth: number;
  quoted: boolean;
  level: number;
}

export declare function parseChatMarkdown(text: string): MarkdownBlock[];
