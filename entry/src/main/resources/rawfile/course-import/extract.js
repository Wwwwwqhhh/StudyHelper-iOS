/* Adapted from baoozak/timetable e4b57df (MIT).
 * Sources: utils/parsers/zhengfang_new.js, qiangzhi.js, dom_matrix_helper.js.
 * See THIRD_PARTY_NOTICES.md. Browser-only code; never reads login fields.
 *
 * MIT License
 * Copyright (c) 2026 baoozak
 *
 * Permission is hereby granted, free of charge, to any person obtaining a copy
 * of this software and associated documentation files (the "Software"), to deal
 * in the Software without restriction, including without limitation the rights
 * to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
 * copies of the Software, and to permit persons to whom the Software is
 * furnished to do so, subject to the following conditions:
 *
 * The above copyright notice and this permission notice shall be included in all
 * copies or substantial portions of the Software.
 *
 * THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 * IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 * FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 * AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 * LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 * OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
 * SOFTWARE.
 */
(function () {
  window.__studyHelperStartImport = function (requestId, system) {
    var slot = { requestId: requestId, result: '' };
    window.__studyHelperCourseImport = slot;
    function text(value) {
      return value == null ? '' : String(value).replace(/<[^>]*>/g, '')
        .replace(/&nbsp;/g, ' ').replace(/&amp;/g, '&').trim();
    }
    function finish(entries, error, term) {
      if (window.__studyHelperCourseImport !== slot) return;
      var result = JSON.stringify({ version: 1, requestId: requestId, system: system,
        origin: location.origin, ok: !error, error: error || '', academicTerm: term || '', entries: entries });
      if (new Blob([result]).size > 2 * 1024 * 1024 || entries.length > 2000) {
        result = JSON.stringify({ version: 1, requestId: requestId, system: system,
          origin: location.origin, ok: false, error: '课表超出读取上限', academicTerm: '', entries: [] });
      }
      slot.result = result;
    }
    function fromZhengfang(list, term) {
      if (!Array.isArray(list) || !list.length) return finish([], '当前学期没有可读取的课程，请核对学期');
      finish(list.map(function (c) {
        return { title: text(c.kcmc), teacher: text(c.xm), location: text(c.cdmc),
          weekday: text(c.xqj), sections: text(c.jcs), weeks: text(c.zcd), startTime: '', endTime: '' };
      }), '', term);
    }
    // Flatten actual table cells, retaining origin cells and spans. Nested tables
    // must not insert unrelated rows into the timetable matrix.
    function gridFor(table) {
      var grid = [];
      Array.from(table.rows).forEach(function (tr, row) {
        grid[row] = grid[row] || [];
        var column = 0;
        Array.from(tr.cells).forEach(function (td) {
          while (grid[row][column]) column++;
          var height = Math.min(td.rowSpan || 1, 100);
          var width = Math.min(td.colSpan || 1, 20);
          for (var dy = 0; dy < height; dy++) {
            grid[row + dy] = grid[row + dy] || [];
            for (var dx = 0; dx < width; dx++) {
              grid[row + dy][column + dx] = { td: td, origin: !dy && !dx, height: height };
            }
          }
          column += width;
        });
      });
      return grid;
    }
    function weekday(value) {
      var match = value.match(/^(?:星期|周)\s*([一二三四五六日天1-7])$/);
      if (!match) return '';
      return String('一二三四五六日'.indexOf(match[1]) + 1 ||
        (match[1] === '天' ? 7 : Number(match[1])));
    }
    function field(block, word) {
      var element = Array.from(block.querySelectorAll('[title]')).find(function (node) {
        return (node.getAttribute('title') || '').indexOf(word) !== -1;
      });
      return element ? text(element.textContent) : '';
    }
    function sectionsAt(grid, row, firstDayColumn) {
      var values = (grid[row] || []).slice(0, firstDayColumn).map(function (cell) {
        return cell ? text(cell.td.textContent) : '';
      });
      return values.find(function (value) {
        return /^(?:第)?\s*\d{1,2}(?:\s*[-—~至,、]\s*\d{1,2})*\s*(?:节)?$/.test(value);
      }) || '';
    }
    function fromQiangzhi(doc) {
      var table = doc.querySelector('#kbtable') || doc.querySelector('table.timetable');
      if (!table) return null;
      var grid = gridFor(table);
      var columns = {};
      grid.slice(0, 5).forEach(function (row) {
        row.forEach(function (cell, column) {
          var day = cell && weekday(text(cell.td.textContent));
          if (day && text(cell.td.textContent).length < 30) columns[column] = day;
        });
      });
      var dayColumns = Object.keys(columns).map(Number).sort(function (a, b) { return a - b; });
      if (!dayColumns.length) return { entries: [], error: '未识别到星期表头，当前强智模板尚不支持' };
      var entries = [];
      grid.forEach(function (row, r) {
        dayColumns.forEach(function (column) {
          var cell = row[column];
          if (!cell || !cell.origin) return;
          var containers = Array.from(cell.td.querySelectorAll('.kbcontent'));
          if (!containers.length) return;
          containers.forEach(function (container) {
            container.innerHTML.split(/<hr\b[^>]*>/i).forEach(function (html) {
              var block = new DOMParser().parseFromString('<div>' + html + '</div>', 'text/html').body;
              var lines = block.innerHTML.replace(/<br\s*\/?>/gi, '\n');
              var plain = new DOMParser().parseFromString(lines, 'text/html').body.textContent || '';
              var parts = plain.split(/\n/).map(text).filter(Boolean);
              if (!parts.length) return;
              var title = parts[0];
              var weeks = field(block, '周') || (parts.find(function (value) {
                return /\d.*周/.test(value);
              }) || '');
              var sections = field(block, '节');
              if (!sections) {
                var nodes = [];
                for (var rr = r; rr < r + cell.height; rr++) {
                  var node = sectionsAt(grid, rr, dayColumns[0]);
                  if (node && nodes.indexOf(node) === -1) nodes.push(node);
                }
                sections = nodes.join(',');
              }
              entries.push({ title: title, teacher: field(block, '教师') || field(block, '老师'),
                location: field(block, '教室') || field(block, '场地'), weekday: columns[column],
                sections: sections, weeks: weeks, startTime: '', endTime: '' });
            });
          });
        });
      });
      return { entries: entries, error: entries.length ? '' : '未找到课程内容，请进入个人课表' };
    }
    try {
      if (system === 'zhengfang_new') {
        // Already-loaded JSON is useful for standard pages and anonymous fixtures.
        if (Array.isArray(window.kbList)) {
          fromZhengfang(window.kbList, text(document.querySelector('#xnm') && document.querySelector('#xnm').value) +
            ' / ' + text(document.querySelector('#xqm') && document.querySelector('#xqm').value));
        } else {
          var year = document.querySelector('#xnm');
          var term = document.querySelector('#xqm');
          var prefix = location.pathname.match(/^(.*?\/jwglxt)\//);
          if (!prefix || !year || !year.value || !term || !term.value) {
            finish([], '请进入新版正方个人课表，选择学年和学期后重试');
          } else {
            var xhr = new XMLHttpRequest();
            var yearValue = year.value;
            var termValue = term.value;
            var termLabel = text(term.options && term.selectedIndex >= 0 ? term.options[term.selectedIndex].text : termValue);
            xhr.open('POST', prefix[1] + '/kbcx/xskbcx_cxXsgrkb.html?gnmkdm=N253508', true);
            xhr.withCredentials = true;
            xhr.timeout = 20000;
            xhr.setRequestHeader('Content-Type', 'application/x-www-form-urlencoded');
            xhr.onload = function () {
              if (xhr.status !== 200 || xhr.responseText.length > 2 * 1024 * 1024) {
                return finish([], '课表请求失败，请检查登录状态或网络');
              }
              try {
                var response = JSON.parse(xhr.responseText);
                fromZhengfang(response.kbList, text(yearValue) + ' / ' + termLabel);
              } catch (_) { finish([], '返回内容不是课表 JSON，请重新登录或确认页面'); }
            };
            xhr.onerror = xhr.ontimeout = function () { finish([], '网络异常或读取超时，请重试'); };
            xhr.send('xnm=' + encodeURIComponent(yearValue) + '&xqm=' + encodeURIComponent(termValue));
          }
        }
      } else if (system === 'qiangzhi') {
        var parsed = fromQiangzhi(document);
        if (!parsed) {
          Array.from(document.querySelectorAll('iframe,frame')).some(function (frame) {
            try { parsed = fromQiangzhi(frame.contentDocument); } catch (_) { /* Keep same-origin policy. */ }
            return !!parsed;
          });
        }
        finish(parsed ? parsed.entries : [], parsed ? parsed.error : '请进入强智个人课表；不支持跨域框架读取');
      } else {
        finish([], '当前教务类型不支持');
      }
    } catch (_) { finish([], '课表读取失败，页面模板可能尚未适配'); }
    return 'started';
  };
})();
