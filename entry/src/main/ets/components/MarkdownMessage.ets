import { LengthMetrics } from '@kit.ArkUI';

import { MarkdownBlock, MarkdownCell, MarkdownRun, parseChatMarkdown } from '../services/ChatMarkdown';
import { StudyColors } from '../theme/StudyTheme';
import { drawChatFormula, formulaDrawingKey, FormulaDrawing } from '../services/NativeFormulaDrawing';
import { MathMessage } from './MathMessage';

interface MarkdownLine {
  runs: MarkdownRun[];
  wideFormula?: MarkdownRun;
}

@Component
export struct MarkdownMessage {
  @Prop @Watch('updateBlocks') text: string = '';

  @Prop embedded: boolean = false;
  onLink: (url: string) => void = () => {};
  @State private blocks: MarkdownBlock[] = [];
  @State private drawings: Map<string, FormulaDrawing> = new Map();
  @State private hasUnsupportedFormula: boolean = false;
  @State private formulasReady: boolean = false;
  @State private showFormulaFallback: boolean = false;
  @State private bodyWidth: number = 0;
  private renderRevision: number = 0;

  aboutToAppear(): void { this.updateBlocks(); }
  aboutToDisappear(): void { this.renderRevision++; }

  private updateBlocks(): void {
    const revision: number = ++this.renderRevision;
    this.drawings = new Map();
    this.hasUnsupportedFormula = false;
    this.formulasReady = false;
    this.showFormulaFallback = false;
    try {
      this.blocks = parseChatMarkdown(this.text);
      this.prepareFormulaDrawings(this.blocks, revision);
    } catch {
      this.blocks = [];
    }
  }

  private async prepareFormulaDrawings(blocks: MarkdownBlock[], revision: number): Promise<void> {

    const requested: Map<string, MarkdownRun> = new Map();
    for (const block of blocks) {
      const groups: MarkdownRun[][] = [block.runs];
      for (const row of block.rows) {
        for (const cell of row) groups.push(cell.runs);
      }
      for (const runs of groups) {
        for (const run of runs) {
          if (run.formula !== undefined) requested.set(formulaDrawingKey(run.formula, run.displayFormula === true), run);
        }
      }
    }
    if (requested.size === 0) return;
    const density: number = this.getUIContext().vp2px(1);
    const result: Map<string, FormulaDrawing> = new Map();
    let count: number = 0;
    for (const key of requested.keys()) {
      if (revision !== this.renderRevision) return;
      if (++count % 4 === 0) await new Promise<void>(resolve => { setTimeout(resolve, 0); });

      if (revision !== this.renderRevision) return;
      const run: MarkdownRun = requested.get(key)!;
      const drawing: FormulaDrawing | null = await drawChatFormula(run.formula ?? '', run.displayFormula === true, density);
      if (drawing !== null) result.set(key, drawing);
    }
    if (revision === this.renderRevision) {
      this.drawings = result;
      this.hasUnsupportedFormula = result.size < requested.size;
      this.formulasReady = true;
    }
  }

  private drawingFor(run: MarkdownRun): FormulaDrawing | undefined {
    return run.formula === undefined ? undefined : this.drawings.get(formulaDrawingKey(run.formula, run.displayFormula === true));
  }

  private markerWidth(marker: string): number {
    return Math.max(16, marker.length * 8);
  }

  private lineWidth(block: MarkdownBlock): number {
    if (this.bodyWidth <= 0) return 0;
    const markerWidth: number = block.marker.length > 0 ? this.markerWidth(block.marker) + 6 : 0;
    return Math.max(1, this.bodyWidth - block.depth * 14 - markerWidth - (block.quoted ? 8 : 0));
  }

  private paragraphLines(block: MarkdownBlock): MarkdownLine[] {
    const width: number = this.lineWidth(block);
    const lines: MarkdownLine[] = [];
    let regular: MarkdownRun[] = [];
    for (const run of block.runs) {
      const drawing: FormulaDrawing | undefined = this.drawingFor(run);
      if (drawing !== undefined && width > 0 && drawing.width > width) {
        if (regular.length > 0) lines.push({ runs: regular });
        lines.push({ runs: [], wideFormula: run });
        regular = [];
      } else {
        regular.push(run);
      }
    }
    if (regular.length > 0) lines.push({ runs: regular });
    return lines;
  }

  private tableColumnWidth(block: MarkdownBlock, index: number): number {
    let width: number = 120;
    for (const row of block.rows) {
      for (const run of row[index]?.runs ?? []) {
        const drawing: FormulaDrawing | undefined = this.drawingFor(run);
        if (drawing !== undefined) width = Math.max(width, drawing.width + 18);
      }
    }
    return width;
  }

  @Builder
  private richRun(run: MarkdownRun, level: number, color: string) {
    if (this.drawingFor(run) !== undefined) {
      ImageSpan(this.drawingFor(run)!.pixelMap)
        .width(this.drawingFor(run)!.width).height(this.drawingFor(run)!.height).verticalAlign(ImageSpanAlignment.CENTER)
    } else if (run.formula !== undefined) {
      Span(this.formulasReady ? '［公式］' : '…').fontColor(StudyColors.muted)
    } else if (run.url !== undefined && /^knowledge:\/\/K[1-9][0-9]*$/.test(run.url)) {
      Span(run.url.substring('knowledge://K'.length))
        .fontSize(10).fontColor(StudyColors.forest).fontWeight(FontWeight.Medium)
        .baselineOffset(LengthMetrics.vp(5))
        .accessibilityText('课程资料引用 ' + run.url.substring('knowledge://K'.length))
        .onClick(() => { if (run.url !== undefined) this.onLink(run.url); })
    } else {
      Span(run.text)
        .fontColor(run.link ? StudyColors.forest : color)
        .fontWeight(level > 0 || run.bold ? FontWeight.Bold : FontWeight.Normal)
        .fontStyle(run.italic ? FontStyle.Italic : FontStyle.Normal)
        .fontFamily(run.code ? 'monospace' : 'sans-serif')
        .decoration({ type: run.strike ? TextDecorationType.LineThrough :
          run.link ? TextDecorationType.Underline : TextDecorationType.None })
        .onClick(() => { if (run.url !== undefined && /^knowledge:\/\/K[1-9][0-9]*$/.test(run.url)) this.onLink(run.url); })
    }
  }

  @Builder
  private richText(runs: MarkdownRun[], level: number, color: string) {
    Text() {
      ForEach(runs, (run: MarkdownRun) => {
        this.richRun(run, level, color)
      })
    }.width('100%').fontSize(level === 1 ? 21 : level === 2 ? 18 : level > 2 ? 16 : 14)
      .lineHeight(runs.some((run: MarkdownRun): boolean => run.formula !== undefined) ? 0 : level > 0 ? 28 : 23)
      .wordBreak(WordBreak.BREAK_WORD)
      .copyOption(CopyOptions.LocalDevice)
  }

  @Builder
  private formulaImage(run: MarkdownRun, drawing: FormulaDrawing) {
    Image(drawing.pixelMap).width(drawing.width).height(drawing.height).objectFit(ImageFit.Contain)
      .accessibilityText(run.text)
  }

  @Builder
  private displayFormula(run: MarkdownRun, block: MarkdownBlock) {
    if (this.drawingFor(run) !== undefined) {
      if (this.drawingFor(run)!.width <= this.lineWidth(block)) {
        this.formulaImage(run, this.drawingFor(run)!)
      } else {
        Scroll() {
          Column() {
            this.formulaImage(run, this.drawingFor(run)!)
          }.padding({ bottom: 5 })
        }.scrollable(ScrollDirection.Horizontal).width('100%').align(Alignment.Start)
          .scrollBar(BarState.On).scrollBarWidth(3).scrollBarColor('#82958A').id('chat-wide-formula')
      }
    } else {
      Text(this.formulasReady ? '此公式暂无法排版' : '…').fontSize(14).fontColor(StudyColors.muted)
    }
  }

  @Builder
  private blockContent(block: MarkdownBlock) {
    if (block.kind === 'code') {
      Scroll() {
        Text(block.code).fontFamily('monospace').fontSize(13).lineHeight(21).fontColor(StudyColors.ink)
          .copyOption(CopyOptions.LocalDevice).padding(10)
      }.scrollable(ScrollDirection.Horizontal).width('100%').align(Alignment.Start)
        .backgroundColor('#F1F2E9').borderRadius(8)
    } else if (block.kind === 'table') {
      Scroll() {
        Column() {
          ForEach(block.rows, (row: MarkdownCell[]) => {
            Row() {
              ForEach(row, (cell: MarkdownCell, index: number) => {
                Column() {
                  this.richText(cell.runs, cell.heading ? 4 : 0, StudyColors.ink)
                }.width(this.tableColumnWidth(block, index)).padding({ left: 8, right: 8, top: 4, bottom: 4 })
                  .backgroundColor(cell.heading ? '#EFF2E8' : StudyColors.surface)
                  .border({ width: 0.5, color: StudyColors.line })
              })
            }
          })
        }.alignItems(HorizontalAlign.Start)
      }.scrollable(ScrollDirection.Horizontal).width('100%').align(Alignment.Start)
    } else if (block.kind === 'rule') {
      Divider().color(StudyColors.line).margin({ top: 3, bottom: 3 })
    } else if (block.runs.length === 1 && block.runs[0].displayFormula === true) {
      this.displayFormula(block.runs[0], block)
    } else {
      Column({ space: 3 }) {
        ForEach(this.paragraphLines(block), (line: MarkdownLine) => {
          if (line.wideFormula !== undefined) {
            this.displayFormula(line.wideFormula, block)
          } else {
            this.richText(line.runs, block.level,
              block.level > 0 ? StudyColors.forest : block.quoted ? StudyColors.muted : StudyColors.ink)
          }
        })
      }.width('100%').alignItems(HorizontalAlign.Start)
    }
  }

  @Builder
  private nativeBody() {
    Column({ space: 8 }) {
      if (this.blocks.length === 0) {
        Text(this.text).fontSize(14).lineHeight(23).fontColor(StudyColors.ink)
          .copyOption(CopyOptions.LocalDevice)
      }
      ForEach(this.blocks, (block: MarkdownBlock) => {
        Row({ space: 6 }) {
          if (block.quoted) {
            Rect().width(2).height(20).radius(1).fill('#B5C2AD')
          }
          if (block.marker.length > 0) {
            Text(block.marker).width(this.markerWidth(block.marker)).fontSize(14).lineHeight(23).fontColor(StudyColors.forest)
          }
          Column() {
            this.blockContent(block)
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        }.width('100%').alignItems(VerticalAlign.Top).padding({ left: block.depth * 14 })
      })
    }.width('100%').alignItems(HorizontalAlign.Start).padding(this.embedded ? 0 : 16)
      .onAreaChange((_old: Area, area: Area) => { this.bodyWidth = Math.max(0, Number(area.width) - (this.embedded ? 0 : 32)); })
  }

  build() {
    Column() {
      if (this.showFormulaFallback) {
        MathMessage({ text: this.text })
      } else {
        this.nativeBody()
      }
      if (this.hasUnsupportedFormula) {
        Button(this.showFormulaFallback ? '返回原生排版' : '查看兼容公式排版')
          .fontSize(11).fontColor(StudyColors.forest).backgroundColor('#F1F3EB')
          .margin({ left: this.embedded ? 0 : 16, bottom: 12 }).onClick(() => { this.showFormulaFallback = !this.showFormulaFallback; })
      }
    }.width('100%').alignItems(HorizontalAlign.Start).backgroundColor(this.embedded ? Color.Transparent : StudyColors.surface)
      .borderRadius({ topLeft: 5, topRight: 18, bottomLeft: 18, bottomRight: 18 })
  }
}
