/* StudyHelper generic, bounded, read-only course observation. Never run during login. */
(function () {
  'use strict';
  function visible(node) {
    var s = node.ownerDocument.defaultView.getComputedStyle(node);
    return s.display !== 'none' && s.visibility !== 'hidden' && !node.hidden && node.getClientRects().length > 0;
  }
  function safeText(node) {
    // Gather text only from visible live nodes, without form values or arbitrary attributes.
    var walker = node.ownerDocument.createTreeWalker(node, 4);
    var parts = [], text;
    while ((text = walker.nextNode())) {
      var parent = text.parentElement;
      if (!parent || parent.closest('script,style,input,textarea,select,button,nav,header,footer,[hidden],[aria-hidden="true"]')) continue;
      if (visible(parent)) parts.push(text.nodeValue.replace(/\s+/g, ' ').trim());
    }
    return parts.filter(Boolean).join('\n').replace(/(?:学号|姓名|联系电话|身份证)\s*[:：]?\s*[^\s]+/g, '[已去除个人资料]')
      .replace(/https?:\/\/[^\s]+/g, '[链接已省略]');
  }
  function isCourseText(text) {
    // Course/teacher labels alone also appear in grades and news tables. Require time structure.
    var day = /星期|周[一二三四五六日天]|\b(?:mon(?:day)?|tue(?:sday)?|wed(?:nesday)?|thu(?:rsday)?|fri(?:day)?|sat(?:urday)?|sun(?:day)?)\b/i.test(text);
    var section = /节次|(?:第)?\s*\d{1,2}(?:\s*[-—–~～至,，、]\s*\d{1,2})*\s*节/.test(text);
    var week = /\d\s*[-~～至—]?\s*\d*\s*周|周次/.test(text);
    return text.length > 2 && section && (day || week);
  }
  window.__studyHelperDetectCourseSystem = function () {
    var documents = [document];
    for (var i = 0; i < documents.length && i < 8; i++) {
      var d = documents[i];
      if ((d.defaultView && Array.isArray(d.defaultView.kbList)) ||
          (d.querySelector('#xnm') && d.querySelector('#xqm') && /\/jwglxt\//.test(d.location.pathname))) return 'zhengfang_new';
      if (d.querySelector('#kbtable,.timetable')) return 'qiangzhi';
      d.querySelectorAll('iframe,frame').forEach(function (f) { try { if (f.contentDocument) documents.push(f.contentDocument); } catch (_) {} });
    }
    return '';
  };
  window.__studyHelperCaptureCoursePage = function (requestId) {
    var result = { version: 1, requestId: requestId, origin: location.origin,
      coverage: 'unknown', issues: [], regions: [] };
    // Scan the entire loaded page, including off-screen DOM, accessible frames and open shadow roots.
    // No click interception, selection state or arbitrary page script is involved.
    var roots = [document], total = 0, courseCount = 0;
    function issue(message) { if (!result.issues.includes(message)) result.issues.push(message); }
    function addBlock(region, node, kind, row, column, rowSpan, columnSpan) {
      if (!visible(node)) return;
      var text = safeText(node);
      if (!text) return;
      if (text.length > 4000 || ++total > 1600) { issue('课表文字或结构超限，请切换更简洁的完整学期视图'); return; }
      var rect = node.getBoundingClientRect();
      var view = node.ownerDocument.defaultView;
      region.blocks.push({ id: region.id + '-b' + region.blocks.length, kind: kind, text: text,
        row: row, column: column, rowSpan: rowSpan, columnSpan: columnSpan,
        x: Math.round(rect.x + view.scrollX), y: Math.round(rect.y + view.scrollY),
        width: Math.round(rect.width), height: Math.round(rect.height) });
      if (kind === 'course') courseCount++;
    }
    function addRegion(kind, label) {
      var region = { id: 'r' + result.regions.length, kind: kind, label: label, blocks: [] };
      if (result.regions.length >= 12) { issue('候选区域过多，请进入单一完整课表视图'); return null; }
      result.regions.push(region);
      return region;
    }
    for (var ri = 0; ri < roots.length && ri < 16; ri++) {
      var root = roots[ri], doc = root.ownerDocument || root;
      root.querySelectorAll('iframe,frame').forEach(function (frame) {
        if (!visible(frame)) return;
        try { if (frame.contentDocument) roots.push(frame.contentDocument); else issue('存在无法读取的框架，请直接进入课表所在页面'); }
        catch (_) { issue('存在跨域或受限框架'); }
      });
      root.querySelectorAll('*').forEach(function (node) { if (node.shadowRoot) roots.push(node.shadowRoot); });
      if (Array.from(root.querySelectorAll('input[type="password"],input[autocomplete="one-time-code"]')).some(visible)) {
        issue('当前页面仍包含登录或验证表单，请进入个人课表');
        continue;
      }
      var tables = Array.from(root.querySelectorAll('table,[role="table"],[role="grid"]')).filter(function (table) {
        return visible(table) && !table.closest('nav,header,footer') && isCourseText(safeText(table));
      });
      // Layout tables must not duplicate a nested timetable's course blocks.
      tables = tables.filter(function (table) { return !tables.some(function (other) { return other !== table && table.contains(other); }); });
      var candidates = Array.from(root.querySelectorAll('article,li,[role="listitem"],div,section')).filter(function (node) {
        if (node.closest('table,[role="table"],[role="grid"],nav,header,footer') || !visible(node)) return false;
        var text = safeText(node);
        return text.length > 5 && text.length < 1500 && isCourseText(text) &&
          !Array.from(node.children).some(function (child) { return isCourseText(safeText(child)); });
      });
      var courseNodes = tables.concat(candidates);
      if (!courseNodes.length) continue;
      function courseScope(node) { return node.closest('section,article,main,form') || root; }
      var scopes = courseNodes.map(courseScope).filter(function (scope, index, all) { return all.indexOf(scope) === index; });
      function belongsToCourses(node) {
        if (node.closest('nav,header,footer,aside')) return false;
        var container = node.closest('section,article,main,form');
        return !container || courseNodes.some(function (course) { return container.contains(course); });
      }
      var context = addRegion('context', '自动保留的学期、表头与周次说明');
      if (!context) break;
      root.querySelectorAll('h1,h2,h3,h4,caption,[role="heading"],p,legend,div,span').forEach(function (node) {
        if (!visible(node) || !belongsToCourses(node) || (!node.matches('caption') && courseNodes.some(function (course) { return course.contains(node); }))) return;
        var text = safeText(node);
        var cue = /课表|学期|周次|所有课程|全部课程|全学期|第\s*\d+\s*周/;
        if (cue.test(text) && text.length < 800 && !Array.from(node.children).some(function (child) { return cue.test(safeText(child)); })) {
          addBlock(context, node, 'context', -1, -1, 1, 1);
          if (/全学期|完整课表|学期课表|全部课程/.test(text)) result.coverage = 'complete';
          if (/仅.*(?:本周|当周|第\s*\d+\s*周)|当前周视图|下一页|尚未加载|^(?:本周|当周|当前周|第\s*\d+\s*周)\s*(?:课表|课程表|课程安排)/.test(text)) issue('页面仅展示部分课程或单周，需切换完整学期视图');
        }
      });
      scopes.forEach(function (scope) {
        var pending = '[aria-rowcount="-1"],[aria-busy="true"],[data-virtualized="true"]';
        if ((scope.matches && scope.matches(pending)) || Array.from(scope.querySelectorAll(pending)).some(function (n) {
          return visible(n) && belongsToCourses(n);
        })) issue('课程列表尚未完整加载');
      });
      root.querySelectorAll('a,button,[role="button"]').forEach(function (n) {
        if (visible(n) && belongsToCourses(n) && /^(下一页|加载更多|next)$/i.test((n.textContent || '').trim()) && !n.disabled && n.getAttribute('aria-disabled') !== 'true') issue('存在未读取的分页或懒加载课程');
      });
      tables.forEach(function (table) {
        var region = addRegion('table', '自动定位的课表表格');
        if (!region) return;
        var occupied = [];
        var rows = Array.from(table.rows || table.querySelectorAll('[role="row"]'));
        rows.forEach(function (tr, row) {
          var col = 0;
          Array.from(tr.cells || tr.querySelectorAll('[role="cell"],[role="gridcell"],[role="columnheader"],[role="rowheader"]')).forEach(function (cell) {
            while (occupied[row] && occupied[row][col]) col++;
            var rs = Math.max(1, Number(cell.rowSpan || cell.getAttribute('aria-rowspan') || 1));
            var cs = Math.max(1, Number(cell.colSpan || cell.getAttribute('aria-colspan') || 1));
            if (rs > 100 || cs > 30) { issue('表格合并结构异常'); return; }
            for (var r = row; r < row + rs; r++) { occupied[r] = occupied[r] || []; for (var c = col; c < col + cs; c++) occupied[r][c] = true; }
            var text = safeText(cell);
            var header = cell.tagName === 'TH' || /header/.test(cell.getAttribute('role') || '') ||
              /^(星期|周)[一二三四五六日天]$|^(第)?\s*\d+\s*[-—~至]?\s*\d*\s*节$|^(节次|时间|周次|课程|教师|教室|星期)$/.test(text);
            addBlock(region, cell, header ? 'header' : text.length > 2 ? 'course' : 'cell', row, col, rs, cs);
            col += cs;
          });
        });
      });
      // Repeated generic records and grid cards; never depend on school-specific class names.
      if (candidates.length) {
        var list = addRegion('list', '自动定位的课程列表与网格');
        if (list) candidates.forEach(function (node, i) { addBlock(list, node, 'course', i, 0, 1, 1); });
      }
    }
    if (roots.length > 16) issue('页面框架或组件层次超限');
    result.regions = result.regions.filter(function (r) { return r.blocks.length > 0; });
    if (!courseCount) issue('未找到可读课程结构，图片或 Canvas 课表暂不支持');
    if (result.issues.length) result.coverage = 'partial';
    var encoded = JSON.stringify(result);
    if (new TextEncoder().encode(encoded).length > 262144) return JSON.stringify({error:'课表信息超过 256 KiB，请切换更简洁的完整学期视图'});
    return encoded;
  };
})();
