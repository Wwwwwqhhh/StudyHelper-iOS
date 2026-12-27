---
document_type: implementation_and_handoff
date: 2026-11-03
baseline_commit: 87c9c4fe9fb277d306cc43c6b03cacfb769c434e
database_schema: 4
resume_scope: same_app_process
---

# LangGraph 课表导入：实施、验收与接手说明

本记录基于本次对话提供的《StudyHelper 代码交接文档（2026-11-03）》和《课间：LangGraph 课表导入后续实施计划》，更新本轮实现状态。现有 App 上已实现网页识别图调度、导入入口反馈、精简上传确认及同进程任务闭环。两台既有模拟器均使用已保存的真实模型连接，完成聊天卡片 → 网页 → 无周次识别 → 手选周次 → 最终确认 → SQLite 保存 → 原卡片完成 → 重启回读。

实施验收时的基线为 main / 87c9c4f，本轮实现以对应 Git 提交记录为准。原有签名配置、历史文档修改和用户提供的未跟踪计划书不纳入本轮提交。

## 1. 分阶段交付

| 阶段 | 交付与证据 |
| --- | --- |
| P1 | 锁文件安装成功，依赖未升级。生成 JS、声明及许可证统一 LF；严格内容比较保留，声明内容篡改测试会失败。生成写入改为临时文件替换，消除并发测试读到半个 JS 的问题。独立样例服务允许无周次页面，真实 HTTP 200 测试通过。 |
| P2 | 明确导入意图才开放导航工具；否定、实现原理和能力询问不开放该工具。无连接、缺 Key、工具关闭有设置入口。初次只回文字时最多一次指定 open_course_import 的请求，仍失败显示“本次未发起导入”及重试、设置、手动入口。原立即保存开关保留。 |
| P3 | 默认展示网页标题、来源、范围、三条有界示例、完整性提醒、模型及用途；技术块和完整原文需展开。摘要完全本地生成。原起止周滚轮、日期滚轮、替换确认及证据保留。 |
| P4 | 正式识别调度改为手机内 StateGraph 的 model / tools 节点。原工具与证据业务提取复用；不包装原完整循环、不回退旧循环。新增同进程任务等待和确认版本校验，保存仍使用原事务和幂等回执。 |
| P5 | APK / 签名 HAP 构建、正常覆盖安装及两端真实模型匿名导入闭环通过。另验证组合查询、开关保存与重启、手动入口、取消和错误页面。具体范围见后文，电脑故障注入不算设备故障注入。 |

本轮全量电脑测试 **423 / 423 通过，无跳过**。日志为 `.local/next-steps-all-delivery.log`。生成检查通过，`git diff --check` 无空白错误。

## 2. 图与业务边界

```mermaid
flowchart TD
  A[学伴 graph.mjs] --> B[合法 open_course_import 调用]
  B --> C[原数据库动作卡片：用户确认]
  C --> D[CourseImportTaskService：同一 taskId]
  M[手动入口：taskId 为 commitId] --> D
  D --> E[原 WebView / observe.js / 冻结快照]
  E --> L[现有本地规则先尝试一次]
  E --> F[本地资料摘要与上传授权]
  F --> G[course-graph.mjs：model ↔ tools]
  G --> H[CourseRecognitionTools：原读取与候选校验]
  H --> I[候选预览 / 用户补周次]
  L --> I
  I --> J[任务继续：核对来源、配置、候选与日期]
  J --> K[原仓库事务 / commitId / receipt]
  K --> N[任务 saved / 原聊天卡片 saved]
```

- `CourseRecognitionTools.ets` 提取原 `CourseAgentService` 的工具定义、30 块 / 12 KiB 读取、已读证据及候选验证操作。`CourseRecognitionPrompt.ets` 保留原识别提示词。采集脚本、候选校验器、解析器、数据库队列和事务没有重写。
- `course-graph.mjs` 决定何时请求模型、分发工具、追加错误反馈、继续修正及结束。最多 32 次模型推进、上下文 700000 字符、图递归限制 70；原工具仍限制三次候选提交。学伴仍单独管理 8 次普通模型 / 12 次工具调用。
- `CourseAgentService` 现在负责原生端口、配置和快照复制、120 秒默认单请求等待、300 秒识别执行等待，以及取消和结果身份验证。它调用生成包的 `runCourseGraph`，没有旧循环回退。取消同时结束等待并调用原生 HTTP cancel，迟到返回不能执行后续工具。
- `scripts/test-course-next-steps.mjs` 从基线提交读取原循环作开发对照，在有周次、无周次和错误候选修正场景逐项比较模型请求、工具反馈和最终草稿。原本的证据、防编造、分页、全局图例、单双周和间断周负例继续执行。

### 同进程如何继续

卡片等待阶段沿用数据库 actionId。确认打开后，taskId 使用同一个 actionId；手动入口使用 commitId，不创建假会话。任务保存原会话和卡片归属，并绑定独立 runId、配置版本及内容、快照 requestId、candidateVersion。

`CourseImportTaskService` 是原生运行层的受控等待协调器。授权后进入 recognizing；合法候选进入 awaiting_weeks / awaiting_save；用户确定周次调用 supplement，重新检查原候选，仅允许填补真正缺失的周次，并推进候选版本；最终确认再次检查绑定、当前配置及冻结网页，记录含草稿和日期的确认摘要。旧运行、旧候选、换页、换配置、旧日期或串会话输入不能复用确认。

**识别图产生合法候选后到达 END。补周次和最终保存继续同一个原生逻辑任务，不再请求模型；本轮未启用 LangGraph checkpointer / interrupt / Command(resume)。** 这是计划允许的运行层受控等待方案，不是跨进程图恢复。等待期间无识别定时器或模型空转，也不刷新或重新赠送识别预算。只有用户主动重试才绑定新的 runId，旧尝试失效。

保存前 `CourseActions` 检查所属任务的确认摘要；真正落盘仍调用 `prepareCourseImportCommit → replaceSchedule → acknowledgeCourseImportCommit`。事务中同时写 receipt 和原 action 的 saved 状态。显示、确认回执或后续步骤报错时，先读真实 receipt；有回执仍显示已保存，不重复写库。补周次后不需要额外模型总结才能成功。

App 重启后内存任务消失，数据库沿用 interrupted 处理；不会自动上传、续跑模型或保存。已经完成的课表、回执和卡片继续保留。schema 仍为 **v4**，没有数据库迁移。

## 3. 入口及查询补充

`CourseImportGuidance` 在本地识别明确导入表达，包括“帮我导入课表”“把教务里的课程同步进来”“重新导入课表”“识别课表”。“先不要导入课表”“导入课表功能怎么实现”“你能导入课表吗”正常回答。该判断是规则，不是通用自然语言分类器；新的表达可继续补回归用例。

首次合法调用立即建原卡片；首次只回文字才追加一次指定工具的请求。`entryModelCalls` 单独计数，上限 1，不改变普通聊天的 8 次预算。未知工具、坏参数、接口拒绝不伪造卡片，也不自动改模型。取消或切会话后不接收旧动作。

本轮设备组合查询发现模型把 2026-11-03 写成周一。查询工具此前只返回日期；现已增加复用本地日期算法计算的 weekday 字段，并要求模型引用原值。新增周一及 2026-11-03 周二断言，鸿蒙真实模型复测正确引用“周二”。课程日期算法本身未修改。

## 4. 两端实际证据

用户在本次对话确认两端均可使用匿名课表保存环境。使用原有 medium_phone 和 Pura 90 Pro，未创建设备、卸载应用或清空数据；未运行会卸载主 App 的 ohosTest 流程。主机内存不足以同时启动两端，故顺序运行。

表中两端“重启回读”首先指正常 App force-stop 后再启动。Android 在最终复测时另发现 Quick Boot 会恢复旧模拟器快照；改用既有 medium_phone 的 `-no-snapshot` 冷启动模式，再次完整导入并保存。此环境现象不等同于 App 单独重启丢数据。首次与最终回执均保留本地证据，下面列最终保存回执。

随后再次关闭并以 `-no-snapshot` 启动整台 Android 模拟器，开学日期 2026-11-03 和原卡片完成状态均保留；[冷启动回读截图](screenshots/langgraph-course-2026-11-03/android-cold-restart-schedule.png)。鸿蒙本轮验证到 App 重启，未另做系统冷启动；其设备配置启用了 Hot Boot，后续应避免用旧模拟器快照恢复后的状态判断 App 持久化。

| 项目 | Android | HarmonyOS |
| --- | --- | --- |
| 既有设备 / 本轮连接号 | medium_phone / emulator-5554 | Pura 90 Pro / 127.0.0.1:5555 |
| 既有真实模型 | qwen3.8-omni-flash | qwen3.8-flash |
| 卡片到保存 | 通过 | 通过 |
| 本轮无周次样例 | generic-no-weeks.html，3 条安排 | 相同样例，3 条安排 |
| 周次及日期 | 用户确定 1–16 周，开学 2026-11-03 | 相同 |
| 识别模型请求 / 候选提交 | 2 / 1 | 2 / 1 |
| 识别执行耗时 | 首次 18983 ms，最终 APK 冷启动复测 14454 ms | 24235 ms |
| 真实保存、原卡片完成、重启回读 | 通过 | 通过 |
| 普通问答 | 通过，1 次模型调用 | 通过，1 次模型调用 |
| 课表＋作业组合查询 | 通过，3 次模型 / 2 次工具 | 通过，3 次模型 / 2 次工具；补 weekday 后复测正确 |
| 开关独立保存、重启保留、恢复原开关 | 通过 | 通过 |
| 手动入口及取消 | 通过 | 通过 |
| 回答期间新建会话，旧回答不进入新会话 | 通过，取消前后截图 | 通过，取消前后截图；数据库增加 interrupted 用户消息 |
| 失败路径 | 错误网页读取失败，未上传或保存；之后主流程成功 | 单周 / 分页不完整样例在本地拒绝，旧保存回执未变 |

普通问答和组合查询都由安装后的 App 调用云端 API，未启动电脑 Agent 服务，也不依赖 IDE 执行图。18765 端口仅提供匿名 HTML；没有承接模型、工具调度或保存。

### 哪个回执证明保存成功

| 平台 | commitId | importId / receipt 对应值 | 安排数 |
| --- | --- | --- | --- |
| Android | import-1793699089714-169862918 | courses-1793699256305-65058248 | 3 |
| HarmonyOS | import-1793697526318-495629758 | courses-1793697662501-161119153 | 3 |

两端 SQLite 回读 schema 为 4，三条安排的 weeks 均为 `[1,2,...,16]`，原卡片为 saved。Android 使用 run-as 读取本机测试数据库副本，鸿蒙使用 sqlite3 -readonly。回执摘录位于 `.local/next-steps-android/final-receipt-evidence.json`、`.local/next-steps-harmony/receipt-evidence.txt`；没有导出密钥或认证头。

共享的匿名截图：

- [Android 上传前摘要](screenshots/langgraph-course-2026-11-03/android-upload-summary.png)、[确认预览](screenshots/langgraph-course-2026-11-03/android-confirmed-preview.png)、[原卡片完成](screenshots/langgraph-course-2026-11-03/android-saved-card.png)。
- [HarmonyOS 上传前摘要](screenshots/langgraph-course-2026-11-03/harmony-upload-summary.jpeg)、[确认预览](screenshots/langgraph-course-2026-11-03/harmony-confirmed-preview.jpeg)、[原卡片完成](screenshots/langgraph-course-2026-11-03/harmony-saved-card.jpeg)。

## 5. 验收矩阵与验证范围

| 计划 ID | 本轮证据 |
| --- | --- |
| BASE-01 | test-agent-runtime-build：四个生成文件及许可证重复生成相同，实际篡改声明后检查失败；全部 423 测试通过。 |
| BASE-02 | test-course-next-steps 启动独立样例服务并请求无周次页面，HTTP 200；两端 WebView 实际访问。 |
| ENTRY-01 | test-app-actions / 配置存储测试；两端关闭、重启、再开启，不修改 URL / Key 草稿。 |
| ENTRY-02–04 | 明确表达、否定、能力询问、原理询问、一次强制补救、未知工具、坏参数、HTTP 拒绝、取消迟到结果的电脑测试；两端真实卡片。 |
| UI-01 | 生产采集脚本回归及双端上传前截图；默认无块 ID，原文可展开，未授权不请求识别。 |
| WEEK-01 | 双端真实无周次识别、保存禁用、补选后启用、确认及重启；原有解析 / SQLite / 周日期测试继续通过。 |
| WEEK-02 | 既有候选、浏览器和缺周次负例继续通过；鸿蒙单周 / 分页页面实际拒绝。 |
| GRAPH-01 | course-graph 源码及随包生成输出；两端真实读取和校验；电脑基线循环对照和错误候选修正。 |
| GRAPH-02 | 任务绑定、候选变更、配置变更、旧确认及手动任务测试；双端补周次和原卡片归属。 |
| GRAPH-03 | 独立 32 次预算、三次候选、总超时、加载失败无回退、原生请求迟到及取消测试；两端切会话。 |
| SAVE-01 | 两端真实确认、回执、重启与教学周日期显示；原数据库与作息测试。 |
| SAVE-02–03 | 真实 SQLite 事务、幂等回执、事务回滚；Actions 双击只写一次、确认摘要不匹配拒绝、保存后 ack 失败仍依据回执显示成功。双端主流程真实 receipt。 |
| REG-01 | 全量回归包括公式、会话、作息、旧规则、生产采集与解析；两端问答、组合查询、历史保留和重启。公式排版、作息编辑及各旧规则模板本轮未再做双端专项人工遍历。 |
| DEVICE-01 | 双端真实匿名保存主流程；手动入口、取消及错误路径如上表。 |
| DEVICE-02 | 正常 entry 安装并运行手机图；无电脑 Agent 服务，无 IDE 运行依赖。HTML 服务只提供测试网页。 |

电脑模拟响应和故障注入不能替代真实模型结果。没有在设备上人为制造磁盘失败、远端坏工具响应或实际网络计费故障；对应路径由电脑端对实际源码及 SQLite 的测试覆盖。

## 6. 资源、构建与继续维护

主生成包由基线 2905600 字节增至 **2910443 字节（+4843）**；runtime-adapter 仍为 137728 字节，许可证仍为 30400 字节。依赖版本与锁文件不变，原生 Set 和两处异步辅助函数兼容转换保留。

对照测试中相同识别场景的模型请求和工具反馈与原循环一致。两端本次无周次识别均为两次请求；周次补充、最终保存和完成提示没有模型调用。入口只回文字的最坏情况额外一次请求，单独计数。取消可能发生在请求发出后，本轮未取得服务商账单或 token 账单，不能把本地调用计数当作收费凭证。

本轮没有同网络、同模型下的新旧原生延迟 A/B，也未测电量或峰值内存，不据上述两次耗时宣称速度优化。

最终安装包保存在忽略目录，避免后续 ace clean 删除另一端的标准构建输出：

- `.local/next-steps-artifacts/StudyHelper-harmony-debug.hap`
- `.local/next-steps-artifacts/StudyHelper-android-debug.apk`

SHA256 和字节数见同目录 `manifest.json`。构建日志分别为 `.local/next-steps-hap-weekday.log`、`.local/next-steps-apk-weekday.log`，APK 原生库和资源检查通过。均使用普通覆盖安装，凭证和数据库保留。

接手入口：`CourseImportTaskService`（任务等待和确认）、`CourseAgentService`（原生预算与取消）、`CourseRecognitionTools`（原证据业务）、`course-graph.mjs`（调度）、`CourseActions`（事务回执及卡片）。修改图源码后仍须重新生成、检查及回归，不能直接编辑生成包。

本轮没有扩展逐课周次、手补单双周、周次来源表、跨进程自动恢复、RAG、网页作业、语音或 iOS；这些仍按原计划单独处理。
