

function escapePositions(text) {
  var positions = [], slash = false;
  for (var at = 0; at < text.length; at++) {
    positions.push(slash);
    slash = text[at] === '\\' ? !slash : false;
  }
  return positions;
}
function closing(text, start, delimiter, inline, budget, escapes) {
  var depth = 0;
  for (var at = start; at < text.length && budget.left > 0; at++) {
    budget.left--;
    if (inline && (text[at] === '\n' || text[at] === '\r')) return -1;
    if (escapes[at]) continue;
    if (depth === 0 && (text.slice(at, at + 3) === '```' || text.slice(at, at + 3) === '~~~')) return -1;
    if (depth === 0 && text.slice(at, at + delimiter.length) === delimiter) {
      if (delimiter !== '$' || (!/\s/.test(text[at - 1] || '') && !/\d/.test(text[at + 1] || ''))) return at;
    }
    if (text[at] === '{') depth++;
    if (text[at] === '}') depth = Math.max(0, depth - 1);
  }
  return -1;
}
export function tokenizeChatFormulas(text) {
  var tokens = [], plain = '', at = 0, count = 0, budget = {left:500000}, escapes = escapePositions(text);
  function flush() { if (plain) { tokens.push({kind:'text', value:plain}); plain = ''; } }
  while (at < text.length) {
    if (budget.left <= 0) return null;
    if ((text.slice(at, at + 3) === '```' || text.slice(at, at + 3) === '~~~') && !escapes[at]) {
      var fence = text.slice(at, at + 3), endFence = text.indexOf(fence, at + 3);
      if (endFence >= 0) {
        flush();
        tokens.push({kind:'text', value:text.slice(at, endFence + 3), literal:true}); at = endFence + 3; continue;
      }

      flush(); tokens.push({kind:'text', value:text.slice(at), literal:true}); break;
    }
    if (text[at] === '`' && !escapes[at]) {
      var endCode = text.indexOf('`', at + 1);
      if (endCode > at + 1 && !/[\r\n]/.test(text.slice(at + 1, endCode))) {
        flush(); tokens.push({kind:'text', value:text.slice(at, endCode + 1), literal:true}); at = endCode + 1; continue;
      }
    }
    var left = '', right = '', display = false;
    if (!escapes[at]) {
      var pair = text.slice(at, at + 2);
      if (pair === '\\[') { left = pair; right = '\\]'; display = true; }
      else if (pair === '\\(') { left = pair; right = '\\)'; }
      else if (pair === '$$') { left = pair; right = pair; display = true; }
      else if (text[at] === '$' && text[at + 1] && !/[\s$]/.test(text[at + 1])) { left = '$'; right = '$'; }
    }
    if (left && count < 256) {
      var end = closing(text, at + left.length, right, !display, budget, escapes);
      if (end >= 0) {
        var expression = text.slice(at + left.length, end);

        var price = left === '$' && /^\d/.test(expression) && /[a-zA-Z\u3400-\u9fff]/.test(expression) && !/[\\^_+*=<>/]/.test(expression);
        if (expression.trim() && !price) {
          flush(); tokens.push({kind:'math', value:expression, display:display, source:text.slice(at, end + right.length)});
          count++; at = end + right.length; continue;
        }
      }
    }
    plain += text[at++];
  }
  flush(); return tokens;
}
