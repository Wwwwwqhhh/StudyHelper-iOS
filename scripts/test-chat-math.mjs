import assert from 'node:assert/strict';
import test, {before,after} from 'node:test';
import {readFile,mkdir} from 'node:fs/promises';
import {createServer} from 'node:http';
import {createRequire,stripTypeScriptTypes} from 'node:module';
import {join,resolve,extname} from 'node:path';
import {fileURLToPath} from 'node:url';
import {parseChatMarkdown} from '../entry/src/main/ets/services/ChatMarkdown.js';
import {layoutFormula} from '../entry/src/main/ets/vendor/native-formula.js';

const require=createRequire(import.meta.url);
let playwright;
try {playwright=require('playwright');} catch {
  playwright=require(join(process.env.STUDYHELPER_TEST_NODE_MODULES ||
    join(process.env.USERPROFILE,'.cache/codex-runtimes/codex-primary-runtime/dependencies/node/node_modules'),'playwright'));
}
const source=await readFile(new URL('../entry/src/main/ets/services/ChatMathService.ets',import.meta.url),'utf8');
const api=await import('data:text/javascript;base64,'+Buffer.from(stripTypeScriptTypes(source,{mode:'transform'})).toString('base64'));
const root=fileURLToPath(new URL('../entry/src/main/resources/rawfile/chat-math/',import.meta.url));
let server,browser,base;
before(async()=>{
  server=createServer(async(req,res)=>{
    try {
      const name=decodeURIComponent(new URL(req.url,'http://local.invalid').pathname);
      const target=resolve(root,'.'+name);
      if(!target.startsWith(resolve(root)+(process.platform==='win32'?'\\':'/'))) {res.writeHead(403);res.end();return;}
      const content=await readFile(target);
      const mime={'.html':'text/html; charset=utf-8','.css':'text/css','.js':'application/javascript','.woff2':'font/woff2','.woff':'font/woff','.ttf':'font/ttf'}[extname(target)]||'application/octet-stream';
      res.writeHead(200,{'Content-Type':mime});res.end(content);
    } catch {res.writeHead(404);res.end();}
  });
  await new Promise(r=>server.listen(0,'127.0.0.1',r));
  base='http://127.0.0.1:'+server.address().port;
  browser=await playwright.chromium.launch({channel:process.env.STUDYHELPER_BROWSER_CHANNEL||'msedge',headless:true,args:['--disable-gpu']});
});
after(async()=>{if(browser)await browser.close();if(server)await new Promise(r=>server.close(r));});
async function pageFor(text,width=390){
  const page=await browser.newPage({viewport:{width,height:850}});
  const requests=[];page.on('request',r=>requests.push(r.url()));
  await page.goto(base+'/index.html');
  await page.waitForFunction(()=>!!window.studyHelperMath);
  await page.evaluate(payload=>window.studyHelperMath.render(payload),{id:1,text});
  await page.evaluate(()=>document.fonts.ready);
  return {page,requests};
}

test('native payload serialization preserves formula text and cannot execute model content',()=>{
  const text=String.raw`</script><img src=x onerror=alert(1)>\[\frac{1}{x}\]`;
  let payload;
  Function('window',api.chatMathRenderScript(text,7))({studyHelperMath:{render(value){payload=value;}}});
  assert.deepEqual(payload,{id:7,text});
  assert.equal(api.hasChatMath(text),true);
  assert.equal(api.hasChatMath('普通回答'),false);
  assert.equal(api.hasChatMath('价格 $100 到 $200'),false);
  assert.equal(api.hasChatMath('`$x^2$` 与未闭合的 \\['),false);
  assert.equal(api.chatMathHeight('StudyHelperMath:7:220',7),220);
  assert.equal(api.chatMathHeight('StudyHelperMath:6:220',7),0);
  assert.equal(api.chatMathHeight('StudyHelperMath:7:999999',7),4800);
  assert.equal(api.chatMathHeight('StudyHelperMath:7:NaN',7),0);
});

test('native Markdown caches parsed blocks and preserves lists, inline styles, and code',()=>{
  const text = '# 复习\n\n**结论：**直接开始。\n\n3. *先看讲义*\n4. 再练习\n\n> 引用\n\n--\n\n' +
    '| 名称 | 值 |\n| --- | --- |\n| 示例 | 2 |\n\n```txt\n**保留源码**\n--\n```';
  assert.equal(api.hasChatMath(text),false);
  const blocks = parseChatMarkdown(text);
  assert.equal(parseChatMarkdown(text),blocks);
  assert.equal(blocks[0].level,1);
  assert.ok(blocks[1].runs.some(run=>run.bold && run.text==='结论'));
  assert.deepEqual(blocks.filter(block=>block.marker).map(block=>block.marker),['3.','4.']);
  assert.ok(blocks[2].runs[0].italic);
  assert.ok(blocks[4].quoted);
  assert.equal(blocks[5].kind,'rule');
  assert.equal(blocks[6].rows[0][0].heading,true);
  assert.equal(blocks[6].rows[1][1].runs[0].text,'2');
  assert.equal(blocks[7].code,'**保留源码**\n--');
});

test('mixed answer keeps Markdown blocks and isolates inline and display formulas for native drawing',()=>{
  const text = String.raw`**结论**：若 \(x^2\) 已知，

\[\frac{1}{\sqrt{x}}\]

可继续计算。` + '\n\n`$example$`\n\n价格 $100 与 $200。';
  const blocks = parseChatMarkdown(text);
  const math = blocks.flatMap(block=>block.runs).filter(run=>run.formula !== undefined);
  assert.deepEqual(math.map(run=>[run.formula,run.displayFormula]),
    [[String.raw`x^2`,false],[String.raw`\frac{1}{\sqrt{x}}`,true]]);
  assert.ok(blocks[0].runs.some(run=>run.bold&&run.text==='结论'));
  assert.ok(blocks.some(block=>block.runs.some(run=>run.code&&run.text==='$example$')));
});

test('native formula engine computes bounded draw shapes offline and rejects invalid TeX',()=>{
  for (const latex of [String.raw`\frac{1}{\sqrt{x^2+1}}`, String.raw`\int_0^1 x^2\,dx`,
    String.raw`\begin{pmatrix}1&2\\3&4\end{pmatrix}`, String.raw`x + \text{中文}`]) {
    const drawing = layoutFormula(latex, true);
    assert.ok(drawing && drawing.width>0 && drawing.height>0);
    assert.ok(drawing.shapes.some(shape => shape.kind==='path' && shape.path.startsWith('M')));
    assert.ok(drawing.shapes.every(shape=>Number.isFinite(shape.sx)&&Number.isFinite(shape.ty)));
  }
  assert.equal(layoutFormula(String.raw`\notARealCommand{x}`, true),null);
  assert.equal(layoutFormula('x'.repeat(1025), true),null);
});

test('notebook limit question preserves bold heading, native formula and all four options',()=>{
  const formula=String.raw`\lim_{x \to 0} \frac{\sqrt{1+3x}-\sqrt{1-x}}{x}`;
  const text='**题目：**\n$$ '+formula+' $$\n\nA. 1\nB. 2\nC. 3\nD. 4';
  assert.equal(api.hasRichChatText(text),true);
  const blocks=parseChatMarkdown(text);
  const runs=blocks.flatMap(block=>block.runs);
  assert.ok(runs.some(run=>run.bold&&run.text==='题目：'));
  const math=runs.filter(run=>run.formula!==undefined);
  assert.equal(math.length,1);assert.equal(math[0].formula.trim(),formula);assert.equal(math[0].displayFormula,true);
  const drawing=layoutFormula(math[0].formula,true);
  assert.ok(drawing&&drawing.width>0&&drawing.height>0&&drawing.shapes.length>0);
  for(const option of ['A. 1','B. 2','C. 3','D. 4']) assert.ok(runs.some(run=>run.text.includes(option)));
});

test('native Markdown retains all formulas in a long integral answer',()=>{
  const examples = Array.from({length:110}, (_,index)=>String.raw`\[ \int x^{${index}}\,dx \]`);
  const blocks = parseChatMarkdown(examples.join('\n\n') + '\n\n' + String.raw`其中 \(C\) 是积分常数。`);
  assert.equal(blocks.flatMap(block=>block.runs).filter(run=>run.formula!==undefined).length,111);
});

test('an inline formula wider than its line keeps its full drawing on a separate row', async () => {
  const source = await readFile(new URL('../entry/src/main/ets/components/MarkdownMessage.ets',import.meta.url),'utf8');
  const methods = source.slice(source.indexOf('  private markerWidth('), source.indexOf('  @Builder'));
  const implementation = stripTypeScriptTypes('class Layout {\n' + methods + '\n}', {mode:'transform'});
  const layout = Function(implementation + ';return new Layout()')();
  layout.bodyWidth = 250;
  layout.drawingFor = run => run.formula ? { width: Number(run.formula) } : undefined;
  const [block] = parseChatMarkdown(String.raw`1. 先算 $210$，然后计算 $240$，最后代入 $32$。`);
  const lines = layout.paragraphLines(block);
  assert.deepEqual(lines.map(line => line.wideFormula?.formula), [undefined, '240', undefined]);
  assert.deepEqual(lines.flatMap(line => line.wideFormula ? [line.wideFormula] : line.runs), block.runs);
  assert.equal(layout.tableColumnWidth({rows:[[{runs:block.runs}]]}, 0), 258);
});

test('native formula paths and fraction bars scale together at high pixel density',async()=>{
  const code=await readFile(new URL('../entry/src/main/ets/services/NativeFormulaDrawing.ets',import.meta.url),'utf8');
  const paint=stripTypeScriptTypes(code.slice(code.indexOf('function paintFormula('),code.indexOf('export async function drawChatFormula')),
    {mode:'transform'});
  const page=await browser.newPage();
  try {
    const integral = layoutFormula(String.raw`\int \frac{1}{\sqrt{1+x^2}}\,dx = \ln\left|x+\sqrt{1+x^2}\right|+C`,true);
    assert.equal(integral?.shapes.filter(shape=>shape.clip).length,2);
    const boxed = layoutFormula(String.raw`\boxed{\text{顶点坐标为 }(4,2)}`, true);
    assert.ok(boxed.shapes.some(shape => shape.kind==='rect' && shape.fill===false && shape.strokeWidth>0));
    const wide = layoutFormula(Array.from({length:30}, (_,i)=>'x^{' + i + '}').join('+'), false);
    for (const layout of [integral,layoutFormula(String.raw`\begin{pmatrix}1&2\\3&4\end{pmatrix}`,true),
      layoutFormula(String.raw`\text{反三角} > \text{对数}`,true), boxed, wide]) {
      const pixels=await page.evaluate(({paint,layout,display})=>{
        return [1,3.5].map(density=>{
          class CanvasAdapter {
            constructor(w,h){this.canvas=new OffscreenCanvas(Math.ceil(w*density),Math.ceil(h*density));}
            getContext(){
              const ctx=this.canvas.getContext('2d');
              ctx.scale(density,density);
              ctx.getPixelMap=()=>ctx.getImageData(0,0,this.canvas.width,this.canvas.height);
              const fill=ctx.fill.bind(ctx);
              // ArkUI applies the device density to canvas positions but reads SVG paths as pixels.
              ctx.fill=path=>{ctx.save();ctx.scale(1/density,1/density);fill(path);ctx.restore();};
              const font=Object.getOwnPropertyDescriptor(Object.getPrototypeOf(ctx),'font');
              Object.defineProperty(ctx,'font',{set:value=>font.set.call(ctx,
                value.replace(/(\d+)(px|vp)/,(_,size,unit)=>(unit==='vp'?size:Number(size)/density)+'px'))});
              return ctx;
            }
          }
          const draw=Function('OffscreenCanvas','RenderingContextSettings','StudyColors',
            paint+'return paintFormula;')(CanvasAdapter,class {},{ink:'#263C35'});
          const {width,height,pixelMap}=draw(layout,display,density);
          let ink=0;
          for(let i=3;i<pixelMap.data.length;i+=4) ink+=pixelMap.data[i]/255;
          return {width,height,pixelWidth:pixelMap.width,pixelHeight:pixelMap.height,ink};
        });
      },{paint,layout,display:layout!==wide});
      const [standard,high]=pixels;
      assert.ok(standard.width>10&&standard.height>10&&standard.ink>40);
      assert.equal(high.width,standard.width);
      assert.equal(high.height,standard.height);
      assert.equal(high.pixelWidth,Math.ceil(standard.width*3.5));
      assert.equal(high.pixelHeight,Math.ceil(standard.height*3.5));
      if (layout === boxed) assert.ok(high.ink / (high.pixelWidth * high.pixelHeight) < 0.4);
      if (layout === wide) assert.ok(standard.width>250&&standard.width<=954);
      const coverageRatio = high.ink / (standard.ink * 3.5**2);
      const tolerance = layout.shapes.some(shape=>shape.kind==='text') ? 0.25 : 0.15;
      assert.ok(Math.abs(coverageRatio - 1)<tolerance, `ink coverage ratio ${coverageRatio}`);
    }
  } finally {await page.close();}
});

test('formula panes survive a quick viewport re-entry and release the oldest offscreen panes',async t=>{
  const ui=await readFile(new URL('../entry/src/main/ets/components/MathMessage.ets',import.meta.url),'utf8');
  const constants=ui.slice(ui.indexOf('const OFFSCREEN_GRACE_MS'),ui.indexOf('@Component'));
  const methods=ui.slice(ui.indexOf('  private cancelRelease()'),ui.indexOf('  build()'));
  const {Pane}=await import('data:text/javascript;base64,'+Buffer.from(stripTypeScriptTypes(
    constants+'export class Pane { paneId = ++nextPaneId; releaseTimer = -1; mounted = false;\n'+methods+'}',
    {mode:'transform'})).toString('base64'));
  t.mock.timers.enable({apis:['setTimeout']});
  const pane=new Pane();
  pane.updateVisibility(true);
  pane.updateVisibility(false);
  t.mock.timers.tick(1500);
  assert.equal(pane.mounted,true);
  pane.updateVisibility(true);
  t.mock.timers.tick(1000);
  assert.equal(pane.mounted,true);
  pane.updateVisibility(false);
  const extra=Array.from({length:3},()=>new Pane());
  extra.forEach(item=>{item.updateVisibility(true);item.updateVisibility(false);});
  assert.equal(pane.mounted,false);
  assert.ok(extra.every(item=>item.mounted));
  t.mock.timers.tick(2000);
  assert.ok(extra.every(item=>!item.mounted));
});

test('native viewport remains bounded in physical pixels across device densities',()=>{
  for(const density of [1,2,2.625,3.5,5]){
    const height=api.chatMathViewportHeight(20000,2048/density);
    assert.ok(height*density<=2048);
    assert.ok(height<=480&&height>=32);
    assert.equal(api.chatMathViewportHeight(80,2048/density),80);
  }
  assert.ok(Number.isFinite(api.chatMathViewportHeight(NaN,NaN)));
});
test('offscreen placeholders reserve bounded space instead of a full long Web surface',()=>{
  for(const text of ['\\(x\\)',('详细解答\n').repeat(10000)]){
    const height=api.chatMathPlaceholderHeight(text);
    assert.ok(height>=80&&height<=528);
  }
});
test('original integral example renders offline with local fonts at narrow phone width',async()=>{
  const text=String.raw`常见不定积分：
\[
\int x^n dx,\quad \int \frac{1}{x}dx,\quad \int e^x dx,\quad \int \sin x dx,\quad \int \cos x dx
\]
逐项使用相应公式即可。`;
  const {page,requests}=await pageFor(text);
  try {
    assert.equal(await page.locator('.katex').count(),1);
    assert.equal(await page.locator('.katex math').count(),1);
    assert.equal(await page.locator('.math-source').count(),0);
    assert.ok(requests.some(url=>url.endsWith('.woff2')));
    assert.ok(requests.every(url=>url.startsWith(base+'/')));
    const geometry=await page.evaluate(()=>({page:document.documentElement.scrollWidth,width:innerWidth,
      math:document.querySelector('.math-display').scrollWidth,box:document.querySelector('.math-display').clientWidth}));
    assert.ok(geometry.page<=geometry.width);
    assert.ok(geometry.math>geometry.box,'long formula should scroll horizontally within its own block');
    await mkdir(new URL('../.local/chat-math/',import.meta.url),{recursive:true});
    await page.locator('#message').screenshot({path:fileURLToPath(new URL('../.local/chat-math/integrals.png',import.meta.url))});
  } finally {await page.close();}
});
test('all four delimiters, fractions, powers, sums and matrices render',async()=>{
  const {page}=await pageFor(String.raw`行内 \(x^2\) 与 $\frac{1}{2}$。
\[\sum_{n=1}^{\infty}\frac{1}{n^2}=\frac{\pi^2}{6}\]
$$\begin{pmatrix}1&2\\3&4\end{pmatrix}$$`);
  try {assert.equal(await page.locator('.katex').count(),4);assert.equal(await page.locator('.math-source').count(),0);}
  finally {await page.close();}
});

test('assistant Markdown lays out Chinese headings, strong text, lists, separators and tables with math',async()=>{
  const text = '# 要点\n\n**结论：**直接开始。\n\n- 第一条，公式 $x^2$\n- 第二条\n\n--\n\n' +
    '| 名称 | 值 |\n| --- | --- |\n| 示例 | 2 |\n\n```txt\n**保留源码**\n--\n```';
  assert.equal(api.hasRichChatText(text), true);
  assert.equal(api.hasRichChatText('普通消息'), false);
  const {page}=await pageFor(text);
  try {
    assert.equal(await page.locator('h1').innerText(),'要点');
    assert.equal(await page.locator('strong').innerText(),'结论');
    assert.equal(await page.locator('li').count(),2);
    assert.equal(await page.locator('li .katex').count(),1);
    assert.equal(await page.locator('hr').count(),1);
    assert.equal(await page.locator('td').count(),2);
    assert.equal(await page.locator('pre code').innerText(),'**保留源码**\n--\n');
  } finally {await page.close();}
});

test('display formulas do not multiply surrounding blank lines into empty message rows',async()=>{
  const {page}=await pageFor('公式如下：\n\n\\[x^2\\]\n\n这就是结果。');
  try {
    assert.equal(await page.locator('.katex').count(),1);
    const height=await page.locator('#message').evaluate(node=>node.getBoundingClientRect().height);
    assert.ok(height<180,'a short explanation and one formula should stay compact');
    const text=await page.locator('#message').innerText();
    assert.match(text,/公式如下/);assert.match(text,/这就是结果/);
  } finally {await page.close();}
});
test('code examples, ordinary prices and unmatched delimiters remain readable text',async()=>{
  const text=String.raw`价格 $100 and $200。代码：\[未闭合。
示例：
`+'`$x^2$`\n```tex\n\\[\\frac{1}{2}\\]\n```';
  const {page}=await pageFor(text);
  try {
    assert.equal(await page.locator('.katex').count(),0);
    assert.match(await page.locator('#message').innerText(),/\$100 and \$200/);
    assert.equal(await page.locator('pre code').innerText(),String.raw`\[\frac{1}{2}\]`+'\n');
    assert.equal(await page.locator('.inline-code').innerText(),'$x^2$');
  } finally {await page.close();}
});
test('invalid formula and missing engine fall back to exact original source',async()=>{
  const raw=String.raw`\[\notARealCommand{x}\]`;
  const {page}=await pageFor(raw);
  try {
    assert.equal(await page.locator('.math-source').innerText(),raw);
    await page.evaluate(()=>{window.katex=undefined;window.studyHelperMath.render({id:2,text:'\\(x^2\\)'});});
    assert.equal(await page.locator('.math-source').innerText(),String.raw`\(x^2\)`);
  } finally {await page.close();}
});
test('model HTML, links and image commands cannot execute or request external resources',async()=>{
  const {page,requests}=await pageFor(String.raw`<img src="https://example.invalid/pixel" onerror="window.injected=1"><script>window.injected=1</script>
\[\href{https://example.invalid}{link}\]
\[\includegraphics{https://example.invalid/image}\]`);
  try {
    assert.equal(await page.locator('#message script, #message img, #message a, #message iframe').count(),0);
    assert.equal(await page.evaluate(()=>window.injected),undefined);
    assert.ok(requests.every(url=>url.startsWith(base+'/')));
    assert.match(await page.locator('#message').innerText(),/<script>/);
  } finally {await page.close();}
});
test('macro loops are bounded and definitions cannot leak into subsequent formulas',async()=>{
  const {page}=await pageFor(String.raw`\[\def\loop{\loop}\loop\]
\[\gdef\foo{x}\foo\]
\[\foo\]`);
  try {assert.equal(await page.locator('.math-source').count(),2);assert.equal(await page.locator('.katex').count(),1);}
  finally {await page.close();}
});
test('history text replacement and long replies report fresh heights without losing the end',async()=>{
  const {page}=await pageFor(String.raw`\(x\)`);
  try {
    const messages=[];page.on('console',m=>{if(m.text().startsWith('StudyHelperMath:'))messages.push(m.text());});
    const text=('这是详细解答中的一行说明。\n').repeat(150)+String.raw`\[\int_0^1 x^2dx=\frac{1}{3}\]`+'\n回答结束';
    await page.evaluate(payload=>window.studyHelperMath.render(payload),{id:2,text});
    await page.waitForFunction(()=>document.querySelector('#message').innerText.includes('回答结束'));
    await page.waitForTimeout(100);
    assert.match(await page.locator('#message').innerText(),/回答结束$/);
    const heights=messages.filter(m=>m.startsWith('StudyHelperMath:2:')).map(m=>Number(m.split(':')[2]));
    assert.ok(heights.some(h=>h>3000));
    await page.evaluate(()=>window.scrollTo(0,document.documentElement.scrollHeight));
    assert.ok(await page.evaluate(()=>document.querySelector('#message').getBoundingClientRect().bottom<=innerHeight+2));
    await page.evaluate(()=>window.studyHelperMath.render({id:3,text:'\\(x\\)'}));
    await page.waitForTimeout(100);
    assert.ok(messages.some(m=>/^StudyHelperMath:3:\d+$/.test(m)&&Number(m.split(':')[2])<200));
  } finally {await page.close();}
});

test('height is delivered even when hidden native WebView animation frames are paused',async()=>{
  const page=await browser.newPage();
  try {
    await page.addInitScript(()=>{window.requestAnimationFrame=()=>0;});
    const messages=[];page.on('console',m=>messages.push(m.text()));
    await page.goto(base+'/index.html');
    await page.waitForFunction(()=>!!window.studyHelperMath);
    await page.evaluate(()=>window.studyHelperMath.render({id:9,text:'\\[\\frac{1}{x}\\]'}));
    await page.waitForTimeout(50);
    assert.ok(messages.some(m=>/^StudyHelperMath:9:\d+$/.test(m)));
    assert.equal(await page.locator('.katex').count(),1);
  } finally {await page.close();}
});

test('pathological unclosed delimiters are bounded and preserve the full original', {timeout:5000}, async()=>{
  for (const text of [String.raw`\[`.repeat(20000), '\\'.repeat(50000)+'[unclosed']) {
  assert.equal(api.hasChatMath(text),false);
  const {page}=await pageFor(text);
  try {
    assert.equal(await page.locator('.katex').count(),0);
    assert.equal(await page.locator('#message').textContent(),text);
  } finally {await page.close();}
  }
});
