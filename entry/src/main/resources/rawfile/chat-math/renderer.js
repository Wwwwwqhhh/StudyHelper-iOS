/* Local-only message rendering. Model text is data, never HTML or JavaScript. */
(function () {
  'use strict';
  var root = document.getElementById('message'), currentId = 0, lastId = -1, lastHeight = -1;
  var markdown = window.markdownit({ html: false, breaks: true, maxNesting: 20 });
  markdown.renderer.rules.link_open = function () { return '<span class="chat-link">'; };
  markdown.renderer.rules.link_close = function () { return '</span>'; };
  markdown.renderer.rules.image = function (tokens, index) { return markdown.utils.escapeHtml(tokens[index].content); };
  markdown.renderer.rules.table_open = function () { return '<div class="table-wrap"><table>'; };
  markdown.renderer.rules.table_close = function () { return '</table></div>'; };
  markdown.renderer.rules.code_inline = function (tokens, index) {
    return '<code class="inline-code">' + markdown.utils.escapeHtml(tokens[index].content) + '</code>';
  };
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
  function tokenize(text) {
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
        // An unfinished code block must not turn example LaTeX into live math.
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
      if (left && count < 100) {
        var end = closing(text, at + left.length, right, !display, budget, escapes);
        if (end >= 0) {
          var expression = text.slice(at + left.length, end);
          // Avoid treating common prices such as "$100 and $200" as math.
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
  function reportHeight() {
    // Report synchronously: some native WebViews pause animation frames while opacity is zero.
    var height = Math.max(1, Math.ceil(root.getBoundingClientRect().height) + 2);
    if (lastId === currentId && lastHeight === height) return;
    lastId = currentId; lastHeight = height;
    console.info('StudyHelperMath:' + currentId + ':' + height);
  }
  function render(payload) {
    if (!payload || !Number.isSafeInteger(payload.id) || payload.id < 1 || typeof payload.text !== 'string') return;
    currentId = payload.id;
    while (root.firstChild) root.removeChild(root.firstChild);
    root.classList.remove('raw-message');
    if (payload.text.length > 60000) renderPlain(payload.text);
    else renderMarkdown(payload.text);
    reportHeight();
    if (document.fonts && document.fonts.ready) document.fonts.ready.then(reportHeight);
  }
  function renderPlain(text) {
    root.classList.add('raw-message');
    root.textContent = text;
  }
  function renderMarkdown(text) {
    if (/\\{64,}/.test(text)) { renderPlain(text); return; }
    var formulas = [], marker = '\uE000M' + currentId + '-';
    while (text.indexOf(marker) >= 0) marker += 'M';
    var tokens = tokenize(text);
    if (tokens === null) { renderPlain(text); return; }
    var source = tokens.map(function (token) {
      if (token.kind === 'text') {
        if (token.literal) return token.value;
        // CommonMark keeps punctuation-ending bold markers literal before a CJK word.
        return token.value.replace(/(\*\*|__)([^*_\r\n]+?)([：；，。！？、）])\1(?=[\u3400-\u9fff])/g, '$1$2$1$3')
          .replace(/(^|\n)( {0,3})--[ \t]*(?=\r?\n|$)/g, '$1$2---');
      }
      var placeholder = marker + formulas.length + '\uE001';
      formulas.push(token);
      return token.display ? '\n\n' + placeholder + '\n\n' : placeholder;
    }).join('');
    // markdown-it is local, with raw HTML disabled and links/images rendered as text.
    root.innerHTML = markdown.render(source);
    if (formulas.length === 0) return;
    var walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT), nodes = [], node;
    while ((node = walker.nextNode())) {
      if (node.data.indexOf(marker) >= 0) nodes.push(node);
    }
    nodes.forEach(function (node) {
      var pattern = new RegExp(marker + '(\\d+)\uE001', 'g'), match, last = 0;
      var fragment = document.createDocumentFragment();
      while ((match = pattern.exec(node.data))) {
        fragment.appendChild(document.createTextNode(node.data.slice(last, match.index)));
        var token = formulas[Number(match[1])];
        fragment.appendChild(token ? renderMath(token) : document.createTextNode(match[0]));
        last = pattern.lastIndex;
      }
      fragment.appendChild(document.createTextNode(node.data.slice(last)));
      node.replaceWith(fragment);
    });
  }
  function renderMath(token) {
      var math = document.createElement('span');
      math.className = token.display ? 'math-display' : 'math-inline';
      try {
        if (token.value.length > 12000 || !window.katex) throw new Error('Unavailable');
        window.katex.render(token.value, math, {displayMode:token.display, throwOnError:true, trust:false,
          strict:'ignore', maxExpand:1000, maxSize:20, macros:{}, output:'htmlAndMathml'});
      } catch (_) {
        math.classList.add('math-source'); math.textContent = token.source;
        math.setAttribute('aria-label', '公式暂无法排版，保留原文');
        math.title = '公式暂无法排版，已保留原文';
      }
      return math;
  }
  if (window.ResizeObserver) new ResizeObserver(reportHeight).observe(root);
  else window.addEventListener('resize', reportHeight);
  document.addEventListener('click', function (event) { event.preventDefault(); });
  window.studyHelperMath = {render:render};
})();
