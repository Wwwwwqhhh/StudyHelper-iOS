# 课程知识库导入与 PDF 验证记录

2026-12-12。在隔离工作树实现并保留本地检查点，已安全同步回原项目；未安装设备、未推送远程。

## 实现边界

- 独立 `knowledge.db` 初始化，不修改业务库或已有 `user_version`；内置“示例·计算机网络”明确标识教学样例。
- 设置入口、课程列表、课程资料子页、搜索、课表/手动课程选择、批量导入、取消、替换、删除及内置启停；不增加主导航。
- Markdown/TXT 使用 UTF-8 严格解码，正文不使用聊天附件的 1500 字符限制。每份 20 MiB、每批 10 份/40 MiB、正文 200 万字符；PDF 最多 500 页。超限不静默截断。
- 独立 Android 文件选择桥，不改变聊天附件选择器；两平台均保存本机受控副本。平台文件 API 仍需实机确认。
- 副本创建前持久化导入标记；发布成功后清标记。重启对照所有已发布 revision 路径，保留历史原件，清理未发布副本并提示重新导入重试。
- 删除获得全部 revision 原件路径后清理；清理失败明确提示，不伪装数据库删除回滚。
- 历史引用展示快照、原版本、更新/删除提示；Markdown/TXT 显示命中前后上下文并可打开全文；PDF 定位原页，支持前后翻页。

## 随包 PDF 依赖

`pdfjs-dist@4.10.38` 的 legacy ESM 构建，Apache-2.0。完整 LICENSE、CMaps、标准字体随 `rawfile/knowledge-pdf` 打包。原 `.mjs` 内容按 `.js` 名称保存，以采用现有 Web 原始资源的 JavaScript MIME 类型。预先加载本机 worker handler，避免跨源 worker 地址；不使用 CDN、独立服务或聊天文件上传。

此版本已包含 CVE-2024-4367 修复，另显式设置 `isEvalSupported:false`。不启用文档脚本、XFA 或注解交互；原生 Web 禁止网络。扫描/空文字页、加密、无效文件和超限均返回明确失败，不发布索引。

依赖来源：[npm 固定版本](https://www.npmjs.com/package/pdfjs-dist/v/4.10.38)。PDF API 参数参考：[PDF.js API](https://mozilla.github.io/pdf.js/api/draft/module-pdfjsLib.html)。

## 已执行证据

- Node 24 执行 `scripts/test-course-knowledge-files.mjs`：7/7，通过完整文字、非法格式/编码/超限、私有路径控制、写失败清理、60 万字节跨块和部分写入、重启清理、历史已提交版本保护。
- Node 24 执行 `scripts/test-course-knowledge-screen.mjs`：7/7。直接提取并编译实际屏幕控制器方法，验证延迟保存→取消→新导入、解析取消/失败、原文/引用迟到、旧列表读取、部分批次提交后取消及文本上下文定位。取消批次、上下文定位及 CRLF 换行定位先观察失败后修复通过。
- `python scripts/test-course-pdf-engine.py`：隔离 headless Edge 158，实际运行随包解析器和 Canvas 渲染；3 页样例提取 844 字符，第 2 页原页 749×1061，PNG 63967 字节，最后一次测量约 0.094 秒。
- 已检查中文、双栏阅读顺序、表格和公式附近文字、α/β/≤/≥/×及页码。实际连续翻页最终正确显示第 3 页。
- 实际 image XObject 无文字 PDF、加密 PDF、501 页 PDF、无效 PDF 均被拒绝。
- 证据：`.local/course-rag/pdf-engine-result.json`、`pdf-reader-extraction.json`、`pdf-reader-page2.png`；这些是本地验证产物，不代表用户课程资料。
- `git diff --check` 通过。

## 仍需人工验收

HarmonyOS/Android 原生 Web 引擎的 ESM 加载、原件文件 API、中文 PDF 提取/翻页和 UI 行为尚未通过设备运行验收。桌面 Edge 测试和双端构建均不能替代这项验收。真实课程召回、实际聊天 API、设备内存与导入耗时另由主任务验收；上述样例不能作为真实课程准确率证据。
