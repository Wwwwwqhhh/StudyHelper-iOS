# 学伴公式显示修复（2026-10-30）

## 原因与结果

原来的 `MessageBubble` 直接用普通 `Text` 显示模型输出，所以 `\int`、`\frac`、`\[...\]` 等 LaTeX 命令也会原样显示。现在含数学标记的学伴消息使用 `MathMessage`，由应用随包提供的 KaTeX 在本地排版；普通消息、用户消息、连接错误和课表导入卡片仍使用原有原生组件。

支持行内 `\(...\)`、`$...$`，以及独立公式块 `\[...\]`、`$$...$$`。积分、分式、上下标、求和、矩阵等使用 KaTeX 支持的语法；并不承诺支持完整 TeX 宏包。普通文字及 Markdown 标题仍按原文呈现，本轮不增加通用 Markdown 渲染。代码块、行内代码中的公式示例不参与排版。对常见价格写法做了避让，未闭合标记与无法解析的公式保留原文。

历史记录不需要重新生成。数据库继续存储原始消息，模型上下文也继续使用原文；没有数据库迁移、重写消息、替换密钥或修改模型连接。

## 本地资源与约束

资源位于 `entry/src/main/resources/rawfile/chat-math/`。随包固定 KaTeX 0.19.1 的脚本、样式和字体，保留原 MIT LICENSE 与 `source.json`。下载 npm 包后核对了 registry 提供的 SHA-512 integrity，不依赖 CDN。依赖来源为 [KaTeX npm 元数据](https://registry.npmjs.org/katex/0.19.1)。

模型输出通过 JSON 参数传入本地页面，然后用文本节点构造内容，不作为 HTML 或脚本执行。公式引擎采用 `trust:false`，限制展开次数与尺寸，每个公式独立使用宏表；页面设有 CSP，原生 Web 关闭网络、在线图片、DOM 存储和外部导航，不注册可调用应用功能的 JS 代理。选项依据 [KaTeX 配置](https://katex.org/docs/options.html)与[安全说明](https://katex.org/docs/security.html)。

消息超过 60,000 字符时保留原生文本显示；单个公式超过 12,000 字符或一条消息超过 100 个公式时，超出部分保留原文。定界符匹配有总扫描预算，避免大量未闭合标记造成反复扫描。引擎或页面加载失败也回退为原文。控制台只接收带本次修订号的尺寸信息，不记录公式正文。

## 跨端布局

本地页面先同步报告内容高度，再在字体或布局变化后更新。不能仅依赖动画帧：鸿蒙模拟器上初始透明 Web 会暂停动画帧，导致排版虽完成但高度回调一直不执行。

原生 Web 默认异步绘制存在物理尺寸限制，过高的长消息会白屏。初版限制为 1,200 vp/7,000 物理像素后，安卓仍复现了嵌套消息中的空白；Web 调试确认正文和公式已在文档内排好，但原生窗口没有显示。现移除 Web 的透明度切换，将单个区域收紧到不超过 480 vp/2,048 物理像素，并仅为可见消息挂载 Web：离屏后销毁页面，用已测量高度占位，重新进入视口时从原文排版。原有日志还出现过 Chromium tile memory 超限警告，这些变化同时降低绘制缓存压力。

超过此尺寸的正文仍完整保留，通过消息内部滚动阅读。公式自身横向溢出时只在公式区域内滚动，不撑宽整页。公式块边界的重复空行仅在显示时压缩，数据库原文不变。尺寸背景依据安装 SDK `web.d.ts` 中异步 Web 7,680 px 的规格，以及[华为 Web 内容布局说明](https://developer.huawei.com/consumer/en/doc/harmonyos-guides/web-fit-content)。

组件销毁或消息替换后，旧的高度回调不能覆盖新消息；8 秒未收到有效排版结果时回退。新增组件与资源共用于 Android 和鸿蒙。

## 验证

- 334 项回归测试全部通过，包括 13 项公式与布局测试。
- Chromium/Edge 直接运行生产页面与脚本：原附件积分例子、四种标记、分式/求和/矩阵、代码与价格、错误公式、引擎缺失、HTML/外链注入、宏循环、消息替换、长回答尾部、暂停动画帧下的高度报告。
- 字体实际从本地测试服务加载；记录的页面请求均为本地资源，没有外网公式服务请求。
- 鸿蒙现有模拟器覆盖安装后，真实历史消息中的公式已正常显示；初版回调超时与长 Web 白屏问题均复现并修正，确认消息内滚动可用。测试没有重问模型，也没有写入新的聊天消息。
- Android 三 ABI APK 与鸿蒙 HAP 构建成功，APK 内公式页面、脚本、样式、字体和原生库核验通过。随后在现有 Android 模拟器 `emulator-5556` 复现空白并覆盖安装修复版，确认历史学习回答的正文、行内与块公式重新可见；切换到无公式区域后，调试接口中的本地公式页面数量降至 0。未改写聊天原文、未清数据，也未重问模型。鸿蒙现有模拟器同时复查。

```powershell
node --test scripts/test-chat-math.mjs
```

最新 334 项测试日志 `.local/chat-math-android-blank-regression.log`；浏览器截图 `.local/chat-math/integrals.png`。安卓复现截图 `.local/chat-math/android/Android-blank-before.png`，修复后截图 `Android-compact-final.png`、`Android-compact-formula-verified.png`；鸿蒙最终截图 `.local/chat-math/harmony/Harmony-compact-settled.jpeg`。安卓截图目录均为 `.local/chat-math/android/`。这些本机记录不随 Git 上传。
