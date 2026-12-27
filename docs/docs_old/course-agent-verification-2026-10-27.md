# 课表 Agent 实现与验证记录

> 文档整理说明（2026-10-29）：本文件保留当时的实施与交接记录。原计划已清理，相关链接统一转到 v2 计划书；新版计划不代表当时的实施依据或已完成功能。历史原文可从 Git 记录查阅。

本文保留首次实现与当时的验证证据。后续已按用户要求移除点选和区域勾选，改为整页扫描、自动定位；最新实现与已有 Pura 90 Pro / 安卓设备复测见 [整页修订记录](course-agent-fullpage-verification-2026-10-27.md)。

之后还重建了全部测试 HTML，并加入本机可编辑作息和 schema v4，见 [时间表及新样例记录](course-times-verification-2026-10-27.md)。

- 日期：2026-10-27。
- 工程：既有 StudyHelper，界面品牌“课间”，包名仍为 `com.hdukk.studyhelper`。
- 基线：`main` / `8e9efdb`；本轮为工作区增量，没有提交、推送或另建业务工程。
- 实施依据：[修订计划](agent-course-plan-v2-2026-10-29.md) 及用户随后确认的一次本地规则检测、受限 AI 修正要求。

## 1. 本轮实现

1. 在原学伴中，模型真实提出 `open_course_import`，App 生成“去导入课表 / 暂不导入”卡片；点击后打开原导入页，关联原会话。历史成功回执不会授予新的读取或保存权限。
2. 输入网址页增加与正方、强智并列的“其他教务系统（AI 通用识别）”。首次不默认选择正方；模板可切换，WebView 登录态保留。
3. 第三项在用户点击读取后进行一次本地特征匹配。匹配现有规则且完整通过时直接预览，标记实际规则来源，不上传模型；未知或不完整时进入通用快照与范围确认。
4. 初版通用观察保留表头、行列、合并关系、位置、课程块与图例，并提供区域核对与点选；点选机制已在后续整页修订中移除。用户允许本次云端识别后，模型才通过工具读取快照。
5. 候选经过原文、星期/节次/周次、完整性与既有格式校验。失败反馈给模型，最多再修正两次；无法据原文解决则返回错误，不发布可保存草稿，不猜测缺失值。
6. 预览可查看原文依据；开学日期仍每次为空，用户填写后确认保存/替换。保存复用原 `StudyRepository` 队列、事务及 `CourseScheduleDate`，模型没有写库工具。
7. schema v3 增加导入动作和提交回执。课程替换与回执/完成动作同事务；重复提交、旧课表版本变化、故障回滚和中断恢复有保护。保存成功不依赖 AI 总结。
8. 保存、取消和识别错误保留原会话关联；重启不恢复未完成卡片的执行权限。工具正文和模型内部推理不自动写入聊天历史。

沿用原纸色、森林绿、字体层级、消息气泡及课表卡片。现有手动规则导入、清空、会话和作业保留；新增连接设置开关只声明工具能力，不能代替真实验证。

## 2. 自动化结果与证据分类

| 验证 | 结果 | 证明的范围 |
| --- | --- | --- |
| 原六个逻辑脚本及新增 Agent 脚本 | 236 项通过，0 失败、0 跳过 | 生产服务逻辑、协议边界、候选校验、SQLite、迁移和状态；网络边界使用替身 |
| 实际 Chromium DOM 测试 | 12 项通过，0 失败、0 跳过 | 生产 `observe.js` 在真实浏览器中的结构读取、八种布局及四项边界；候选采用独立预期数据，不等于真实模型识别 |
| 指定云端模型 | 八种布局逐字段通过 | 真实模型调用工具、读取结果、提交候选和本地校验；与独立预期数据比较 |
| 首次及历史已保存后的再次导入意图 | 真实提出导航工具 | 使用生产 `AIConversation` 和真实模型，确认历史完成状态不替代新动作 |
| Android 原生流程 | 14 项完整链路检查通过 | 学伴卡片、WebView、真实模型、原生确认、SQLite 和冷启动 |
| HarmonyOS 原生流程 | 14 项完整链路检查通过 | 同上；两端分别运行，未用一端结果替代另一端 |

自动化合计 **248 项**，另有真实模型和原生模拟器流程。Node 的类型擦除/SQLite 实验提示、SDK 既有跨端能力警告和 Gradle 弃用提示不计为测试失败；没有据此升级工具链。

## 3. 匿名 HTML 与真实模型比对

使用用户授权的 HTTPS 兼容连接，模型为 `qwen3.8-flash`。只发送匿名测试课表；连接密钥没有写入源码或文档。

本轮结束前已扫描待跟踪的项目文本文件，未发现本次测试密钥，并删除临时明文凭证文件。测试模拟器应用内通过原有私有设置保存的连接保留，便于用户继续检查。

逐字段比较课程名、教师、教室、星期、拆分后的节次和周次集合；条数相同不能代替字段正确。

| 文件 | 布局/特征 | 预期安排 | 真实模型结果 |
| --- | --- | --- | --- |
| [generic-table.html](../../scripts/fixtures/course-import/generic-table.html) | 星期列换序、周末、单双周 | 3 | 逐字段一致 |
| [generic-merged.html](../../scripts/fixtures/course-import/generic-merged.html) | 多层表头、rowspan/colspan、缺教师 | 3 | 逐字段一致 |
| [generic-list.html](../../scripts/fixtures/course-import/generic-list.html) | 课程明细、不连续节次、分段单双周、未知可选字段 | 4 | 逐字段一致 |
| [generic-grid.html](../../scripts/fixtures/course-import/generic-grid.html) | 无 table 的 DOM 课程网格 | 3 | 逐字段一致 |
| [generic-multicourse.html](../../scripts/fixtures/course-import/generic-multicourse.html) | 同格多课、不同周次和地点 | 3 | 逐字段一致 |
| [generic-legend.html](../../scripts/fixtures/course-import/generic-legend.html) | 课程明细表、全局周次图例 | 2 | 逐字段一致 |
| [generic-holdout-vertical.html](../../scripts/fixtures/course-import/generic-holdout-vertical.html) | 保留样本：星期沿行、节次沿列的转置表格 | 2 | 逐字段一致 |
| [generic-holdout-aria.html](../../scripts/fixtures/course-import/generic-holdout-aria.html) | 保留样本：ARIA 表格、不连续节次 | 3 | 逐字段一致 |

前六份参与开发迭代；后两份在本轮生产实现冻结后新增并验证，没有为它们改生产解析代码。预期数据见 [generic-expected.json](../../scripts/fixtures/course-import/generic-expected.json)。这些是匿名布局样本，不是对应真实学校的适配认证。

另有三份负例：[单周/分页](../../scripts/fixtures/course-import/generic-partial.html)、[缺周次](../../scripts/fixtures/course-import/generic-missing.html)、[提示注入与假敏感哨兵](../../scripts/fixtures/course-import/generic-injection.html)。浏览器测试验证不完整状态、隐藏资料不进入快照、缺字段不能编造；逻辑测试拒绝错误星期、节次、周次、教师、跨区域证据、未读课程块、截断/非法工具消息及超次修正。

## 4. 两端实际运行

均为本轮新建的匿名模拟器，名称 `StudyHelper_Agent_Test`；未覆盖或清除个人设备课表。

| 项目 | Android | HarmonyOS |
| --- | --- | --- |
| 目标 | `emulator-5560`，Android API 36，x86_64 | `127.0.0.1:5555`，HarmonyOS 7.0.0 / API 26，x86_64 |
| 构建 | 既有完整 Android 脚本成功，APK ABC/资源/运行库检查通过 | 既有 ACE 签名 HAP 构建成功 |
| 安装 | 既有包名覆盖安装，保留测试数据 | 同左 |
| 真实模型导入样本 | `generic-table.html`，3 条安排 | `generic-list.html`，4 条安排 |
| 完整链路 | 14 项通过 | 14 项通过 |
| 保存后的可用性 | 进入第 1 周星期三可显示“线性代数”，冷启动后仍可读回 | 对应日期可显示“操作系统”，冷启动后仍可读回 |
| 规则/完整性边界 | 8 项通过：单周拒绝、本地规则命中和取消保留旧课表 | 同样 8 项通过 |

完整链路包含：学伴表达意图 → 真实工具卡片 → 用户确认 → 第三模板 → 用户读取 → 范围确认 → 模型工具循环 → 日期必填及替换确认 → 保存 → 原会话成功回执 → 进程冷启动 → 实际课程显示。

测试中修正了配置输入的显式值同步，并使用 URL 输入模式避免地址被普通文本输入方式改写。测试脚本校对公共输入、不回显密钥；重新建立本地端口转发，并等待读取按钮就绪。构建过程中端口转发或截图传输的失败没有算作成功验收，后续重新执行对应检查。

## 5. 逻辑与存储检查

- 来源 `ai_generic` 同时进入类型边界、标准化、仓库白名单、预览和测试；没有只增加 UI 选项。
- 一个合法 AI 草稿经生产 SQLite 仓库保存、读回后，通过生产日期服务按教学周展示。
- v1/v2 升级、新安装、未知高版本拒绝、旧任务/会话/课表保留。
- 回执写入故障使课程替换回滚；同一确认重复提交最多一次；确认内容或被替换课表版本变化被拒绝。
- 提交前的待核对标记和已提交回执区分中断/成功；清空当前课表不会删除历史提交证据或自动恢复旧课表。
- 卡片只能打开一次，未完成动作重启后失效；保存和动作完成保持一致；迟到进度不能覆盖终态。
- 工具调用/结果按编号关联，按完整问答片段裁剪；普通文本的空/null 工具字段保持兼容。
- 缺失信息、错误证据和不具备课表特征的结果不进入保存；并不只依赖模型自报置信度。

## 6. 复现入口

在项目根目录运行本地 fixture 服务：

```powershell
node scripts/course-import-fixture-server.mjs
```

基础检查：

```powershell
node --test scripts/test-ai-config.mjs scripts/test-ai-chat.mjs scripts/test-ai-connection.mjs scripts/test-ai-runtime-store.mjs scripts/test-course-import.mjs scripts/test-study-storage.mjs scripts/test-course-agent.mjs
node --test scripts/test-course-agent-browser.mjs
```

原生脚本为 `scripts/course-agent-real-smoke.ps1`、`scripts/course-agent-native-boundaries.ps1` 和 `scripts/course-agent-smoke.ps1`。后者只允许空匿名环境的首次导入；前两者本轮只针对已明确创建的匿名目标。需要真实模型时先在测试应用连接设置中配置，启用工具后保存。配置辅助脚本和真实模型脚本从本地私有文件读取凭证，不能把密钥写进脚本、命令示例或提交到 Git。

桌面真实模型脚本支持 `STUDYHELPER_REAL_FIXTURES` 选择样本，并通过 `STUDYHELPER_REAL_FIXTURE_BASE_URL` 指定本地服务。浏览器依赖路径可通过 `STUDYHELPER_TEST_NODE_MODULES` 提供。两个保留样本测试使用独立的 18766 本地服务，避免重启手机正在使用的服务。

## 7. 未覆盖与使用限制

- 未执行真实学校账号登录、SSO、验证码或校内真实课表验收。匿名布局成功不等于已覆盖全国学校。
- 只支持可读 DOM/文字和允许访问的结构。图片、Canvas、封闭 Shadow DOM、跨域受限框架与视觉识别未作为本轮通过能力。
- 对已发现的单周、未读分页、超限和加载问题会拒绝；无法自动证明任意网站的隐式数据都已加载，用户必须确认范围并核对内容。
- 模型可保证的不是任意网页语义绝对正确。本轮用原文证据、确定性字段校验、独立样本比对及最终用户预览降低错误；数据写入兼容性与存储原子性由本地代码约束。
- 当前支持节次；只有钟点、没有可靠节次映射的页面不能猜测转换。必要信息不足时需返回网页重新读取，未提供完整课程手工编辑器。
- 实际运行验证针对模拟器；Android ARM64 真机、更多系统/渲染环境、iOS、课表聊天查询和视觉扩展仍需后续工作。

本轮不包含提交/推送。原有 `build-profile.json5` 签名配置与 `BottomSheet.ets` 本地改动保留。

## 8. 原生运行界面（模拟器截图）

以下均为运行中的应用画面，课表来自匿名 HTML；没有模型密钥或学校账号。

Android 学伴卡片与预览：

![Android 三模板入口](screenshots/course-agent-2026-10-27/android-template-options.png)

![Android 学伴导入卡片](screenshots/course-agent-2026-10-27/android-chat-card.png)

![Android AI 识别预览](screenshots/course-agent-2026-10-27/android-ai-preview.png)

HarmonyOS 学伴卡片与保存后的课表：

![HarmonyOS 学伴导入卡片](screenshots/course-agent-2026-10-27/harmony-chat-card.jpeg)

![HarmonyOS 已保存课程](screenshots/course-agent-2026-10-27/harmony-saved-course.jpeg)
