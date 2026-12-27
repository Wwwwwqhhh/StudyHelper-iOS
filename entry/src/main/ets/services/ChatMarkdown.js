
import markdownIt from '../vendor/markdown-it.js';
import { tokenizeChatFormulas } from './ChatFormulaTokens.js';

const parser = markdownIt({ html: false, breaks: true, maxNesting: 20 });
const cache = new Map();
const STYLES = { strong: 'bold', em: 'italic', s: 'strike', link: 'link' };

function inlineRuns(children, marker, formulas) {
  const active = { bold: 0, italic: 0, strike: 0, link: 0 };
  let url;
  const runs = [];
  for (const child of children || []) {
    const edge = child.type.match(/^(strong|em|s|link)_(open|close)$/);
    if (edge) {
      if (edge[1] === 'link') url = edge[2] === 'open' ? child.attrGet('href') : undefined;
      active[STYLES[edge[1]]] += edge[2] === 'open' ? 1 : -1;
      continue;
    }
    const text = child.type === 'hardbreak' || child.type === 'softbreak' ? '\n' : child.content;
    if (!text) continue;
    const style = { bold: active.bold > 0, italic: active.italic > 0, strike: active.strike > 0,
      code: child.type === 'code_inline', link: active.link > 0, ...(url ? { url } : {}) };
    if (formulas.length === 0 || !text.includes(marker) || style.code) {
      runs.push({ text, ...style });
      continue;
    }
    let offset = 0;
    for (const match of text.matchAll(new RegExp(marker + '(\\d+)\uE001', 'g'))) {
      if (match.index > offset) runs.push({ text: text.slice(offset, match.index), ...style });
      const formula = formulas[Number(match[1])];
      runs.push(formula ? { text: formula.source, ...style, formula: formula.value, displayFormula: formula.display } :
        { text: match[0], ...style });
      offset = match.index + match[0].length;
    }
    if (offset < text.length) runs.push({ text: text.slice(offset), ...style });
  }
  return runs;
}

function normalizeProse(text) {

  return text.split(/(```[\s\S]*?(?:```|$)|~~~[\s\S]*?(?:~~~|$)|`[^`\r\n]+`)/g)
    .map((part, index) => index % 2 ? part : part
      .replace(/(\*\*|__)([^*_\r\n]+?)([：；，。！？、）])\1(?=[\u3400-\u9fff])/g, '$1$2$1$3')
      .replace(/(^|\n)( {0,3})--[ \t]*(?=\r?\n|$)/g, '$1$2---')).join('');
}

export function parseChatMarkdown(text) {
  const prior = cache.get(text);
  if (prior) {
    cache.delete(text);
    cache.set(text, prior);
    return prior;
  }
  const result = [];
  const formulas = [];
  let marker = '\uE000F-';

  while (text.includes(marker)) marker += 'F';
  const segments = /[\\$]/.test(text) ? tokenizeChatFormulas(text) : [];
  let source = text;
  if (segments?.some(segment => segment.kind === 'math')) {
    source = segments.map(segment => {
      if (segment.kind !== 'math') return segment.value;
      const label = marker + formulas.length + '\uE001';
      formulas.push(segment);
      return segment.display ? '\n\n' + label + '\n\n' : label;
    }).join('');
  }
  const tokens = parser.parse(normalizeProse(source), {});
  const lists = [];
  const items = [];
  let quoteDepth = 0;
  let table, row, cell;

  function block(kind, level = 0) {
    const item = items[items.length - 1];
    const marker = item?.marker || '';
    if (item) item.marker = '';
    const value = {
      kind, level, marker, runs: [], rows: [], code: '',
      depth: Math.min(4, Math.max(0, lists.length - 1)), quoted: quoteDepth > 0
    };
    result.push(value);
    return value;
  }

  for (let i = 0; i < tokens.length; i++) {
    const token = tokens[i];
    switch (token.type) {
      case 'blockquote_open': quoteDepth++; break;
      case 'blockquote_close': quoteDepth--; break;
      case 'bullet_list_open': lists.push({ ordered: false, value: 1 }); break;
      case 'ordered_list_open': lists.push({ ordered: true, value: Number(token.attrGet('start') || 1) }); break;
      case 'bullet_list_close':
      case 'ordered_list_close': lists.pop(); break;
      case 'list_item_open': {
        const list = lists[lists.length - 1];
        items.push({ marker: list.ordered ? String(list.value++) + '.' : '•' });
        break;
      }
      case 'list_item_close': items.pop(); break;
      case 'heading_open':
      case 'paragraph_open':
        if (tokens[i + 1]?.type === 'inline') {
          block('text', token.type === 'heading_open' ? Number(token.tag.slice(1)) : 0).runs =
            inlineRuns(tokens[++i].children, marker, formulas);
        }
        break;
      case 'fence':
      case 'code_block': block('code').code = token.content.replace(/\n$/, '').replace(
        new RegExp(marker + '(\\d+)\uE001', 'g'), (label, index) => formulas[Number(index)]?.source ?? label); break;
      case 'hr': block('rule'); break;
      case 'table_open': table = block('table'); break;
      case 'table_close': table = undefined; break;
      case 'tr_open': row = []; table.rows.push(row); break;
      case 'th_open':
      case 'td_open': cell = { heading: token.type === 'th_open', runs: [] }; row.push(cell); break;
      case 'th_close':
      case 'td_close': cell = undefined; break;
      case 'inline': if (cell) cell.runs = inlineRuns(token.children, marker, formulas); break;
    }
  }
  cache.set(text, result);
  if (cache.size > 48) cache.delete(cache.keys().next().value);
  return result;
}
