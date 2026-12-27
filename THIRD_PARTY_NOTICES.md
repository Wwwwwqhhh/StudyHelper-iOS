# Third-party notices

## LangGraph native Agent runtime

The native Agent runtime uses @langchain/langgraph 1.6.0 and its locked
dependencies, with standard-interface compatibility packages. Exact versions
are recorded in `tools/agent-runtime/package-lock.json`. Full dependency
license notices are bundled in
`entry/src/main/resources/rawfile/agent-runtime-licenses.txt` and regenerated
by `scripts/build-agent-runtime.mjs`. This includes MIT and ISC notices.

The build normalizes an esbuild-generated async helper's null argument list
to an empty array for the Ark runtime; framework package sources are not edited.
The compatibility layer and native bindings are maintained in this project.

Two npm distributions omit a standalone license file; upstream license copies
are retained in `tools/agent-runtime/licenses/`:
- https://github.com/cfworker/cfworker/blob/main/LICENSE.md
- https://github.com/dqbd/tiktoken/blob/main/LICENSE

## baoozak/timetable

Course import extraction adapts the provider/parser separation, new Zhengfang
field mapping and Qiangzhi table-grid approach from:
https://github.com/baoozak/timetable/tree/e4b57dfa63359320ad0642aaf8c1f703e9236101

Reference files: `pages/import/import.vue`, `utils/parsers/zhengfang_new.js`,
`utils/parsers/qiangzhi.js`, `utils/parsers/dom_matrix_helper.js`, `utils/parser.js`.

Modified for ArkUI-X: bounded JSON polling, strict normalization, fragment-specific
week parity, no guessed sections/semester, per-import date and atomic persistence.
No notification, background-service or school catalogue code is included.

MIT License

Copyright (c) 2026 baoozak

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

Sleepy was consulted for interaction design only; no GPL-licensed source code
from Sleepy is included in this implementation.
