# StudyHelper 开发交接（2026-11-27）

本文压缩本对话的有效上下文，供新对话接手。事实、用户已确认需求与讨论建议分开记录；讨论不代表授权开发。

## 1. 环境与协作约定

- 项目：`F:/develop/StudyHelper`，Windows / PowerShell，时区 Asia/Shanghai。
- 用户要求中文交流；遇到实质性需求疑问应询问，已明确的工作继续完成。
- 延续现有 UI 的配色、形态与交互；优先复用已有代码。
- 不为普通分析自动创建文档；此次明确要求交接文档。
- 不主动提交 Git。用户要求提交时，通常指定 GitHub 主分支、中文 commit，内容自拟。
- Git、构建、文件处理优先 CLI。用户曾因 computer-use 造成显存问题，不要为这些任务打开桌面自动化。
- 不覆盖用户课表和现有数据。安卓后来由用户导入了真实课表，用户明确要求保留并用于验收；鸿蒙课表也是真实本学期课表。
- 不复制历史对话中出现的账号密码、API 密钥或签名私密配置到文档、日志、提交。

## 2. Git 基线与未提交内容

2026-11-27 检查：最近提交为 `302bd14`（2026-11-24），中文标题：**新增学伴工具权限管理，优化本地语音启动与设置体验**。此前已推送并核对 GitHub main；本次交接未重新查询远端。

仓库：https://github.com/James-J-Z/StudyHelper

当前已有 8 个修改文件，另加本交接文档：

| 文件 | 来源与处理原则 |
| --- | --- |
| `build-profile.json5` | 预先存在的个人 DevEco 签名配置修改，保留，勿盲目提交 |
| `entry/.gitignore` | 预先存在的 `/build` → `/buildd` 改动，尚未处理，勿随手覆盖 |
| `entry/src/main/ets/agent/AgentModelBridge.ets` | 预先存在的 import 换行调整，保留 |
| `tools/agent-runtime/src/graph.mjs` | 本轮仅将英文注释译为中文 |
| `tools/agent-runtime/src/course-graph.mjs` | 同上 |
| `tools/agent-runtime/src/homework-agent.mjs` | 同上 |
| `tools/agent-runtime/src/homework-graph.mjs` | 同上 |
| `tools/agent-runtime/src/native-collections.mjs` | 同上 |

五个源文件仅修改注释，第三方依赖与许可证未改；`node scripts/build-agent-runtime.mjs --check` 已通过，无需因注释修改重新生成运行包。不要把这次改注释说成业务功能开发。

## 3. 技术栈与 LangGraph 位置

- ArkUI-X 跨端原生 App，业务主体为 ArkTS `.ets`；安卓宿主有 Java，鸿蒙本地语音有 C++ NAPI。
- 本地 SQLite / RDB 存储课表、作业、会话及配置。
- LangGraph.js `1.6.0`、LangChain core `1.3.2`，由 esbuild 打包成随 App 分发的 JavaScript，再由原生 Ark 运行时执行；手机不运行 Node 服务。
- 大模型通过云端 OpenAI 兼容 Chat Completions API 调用。LangGraph 在手机本地编排流程，模型返回工具调用，原生代码验证并执行。
- LangGraph.js 是依赖名称，不是名为 `LangGraph.js` 的单文件，也无需用户另装应用。

重要路径：

| 内容 | 路径 |
| --- | --- |
| 依赖声明 | `tools/agent-runtime/package.json` |
| 本机框架实现 | `tools/agent-runtime/node_modules/@langchain/langgraph/dist/` |
| 学伴通用图 | `tools/agent-runtime/src/graph.mjs` |
| 课表识别图 | `tools/agent-runtime/src/course-graph.mjs` |
| 学习通模型 Agent | `tools/agent-runtime/src/homework-agent.mjs` |
| 作业同步流程图 | `tools/agent-runtime/src/homework-graph.mjs` |
| 加载入口 | `entry/src/main/ets/agent/NativeAgentEnvironment.js` |
| 生成运行包 | `entry/src/main/ets/agent/generated/agent-runtime.js` |
| 构建脚本 | `scripts/build-agent-runtime.mjs` |

维护流程优先修改 `src` 源码，按目录 README 生成并校验。不要手工修改 node_modules 或庞大的生成包。早期接入约八万行增量主要来自打包第三方依赖，并非手写业务代码。

## 4. 已完成的主要功能与规则

### 4.1 学习通作业

- 在 App 设置中本地登录学习通，凭据和会话不交给大模型。
- 用户可在学伴表达同步意愿；作业页同步入口跳到学伴发送请求。
- 读取普通课程作业，关联本地当前学期课程；重名、别名或学期不明时让用户确认绑定。
- 不作答、不提交，不包含互评、章节测验或考试。
- 字段包括名称、课程、发布时间、截止时间、状态、得分；作答开始时间作为发布时间。
- 状态为未完成、待批阅、已完成；课程读取失败保留旧数据，成功课程先保存并报告失败项。
- 稳定同步标识为 `cx:<account>:<course>:<class>:<work>`，重同步更新同一记录；本地删除后再次同步可重新导入。
- **最新规则：学习通导入项只允许查看和删除，不能编辑、勾选完成。** 此规则覆盖早期允许改名称、时间或手动完成的讨论。
- 手工作业可增删改查。未完成或待批阅点击勾选均弹评分框；跳过评分进入待批阅，填分进入已完成，0 分有效。已评分编辑不允许清空分数；完成后不回退未完成。
- 排序严格优先：状态 → 手工优先 → 截止时间早优先 → 课程聚簇。聚簇不能破坏前三项顺序。
- 仅未完成作业在距离截止不足 12 小时或逾期时标红，待批阅不标红；发布时间、截止时间相邻行。
- SQLite schema 版本曾升级到 5；继续开发前以源码确认。
- 旧双端真实站点验收有 9/12 门课程匹配、10 项作业（3 未完成、3 待批阅、4 已完成），保留 3 项手工作业。**该记录不能当作最新模型 Agent 全链路实站验收结果。**
- 当前读取的是作业元数据，尚未完成逐题读取与错题识别。

### 4.2 学伴与附件显示

- 普通回答使用原有气泡，回复宽度收窄，为手指操作留空间。
- Markdown：markdown-it `15.0.3` 分词，公式保护后转 ArkUI 原生文本/段落/列表等组件。
- 公式：MathJax `3.2.2` 生成 SVG 路径几何，经 OffscreenCanvas 绘制为 PixelMap，以 ImageSpan/Image 显示并缓存；存在 KaTeX 回退方案。长公式支持横向查看。
- 主要回答显示不依赖整条 WebView；长回复限制高度，单条回复滚动条在右侧。
- 附件入口、附件图标/文件名展示已接入；图片/PDF 使用对应模型消息格式，Office 文件经支持的 Qwen 文件提取流程。不能将供应商能力当作所有模型都支持。
- 已有模型视觉能力检查，不支持时应拒绝图片请求。
- 本地会话附件主要保留元数据，不能假设原文件二进制已永久保存。
- 学伴快捷提示采用“你可以做什么”，移除冗余标题、AI 连接小按钮等。

### 4.3 AI 工具权限（11月24日完成）

- 设置新增工具箱图标入口“AI 工具权限”，说明文字为“查询学伴可使用的工具”。
- 连接级保存总开关和四项权限：`query_schedule`、`query_homework`、`open_course_import`、`open_homework_sync`。
- 注册工具时筛选，调用时再次检查，运行中撤权也受控；拒绝查询作业时不再自动把作业上下文塞给模型。
- 旧连接保留此前默认行为，模型选择/保存失败不能破坏原配置。
- AI 连接设置改为全屏，旧页面的工具管理按钮和相关回调已清理。
- 主要文件：`AIToolSettingsSheet.ets`、`AIConfigParser.ets`、`AIConnectionService.ets`、`AIConversation.ets`、`AgentToolRegistry.ets`、`AIKeySheet.ets`。

### 4.4 课表与设置 UI

- 课表顶部保留开学日期到最后有课周周末的日期区间，导入图标同行。
- 清空课表从设置移到课表页，采用与作业页相同的红色垃圾桶样式。
- 作业页有清空、AI 导入图标和添加手工作业入口。
- 学习通图标以原生 UI 绘制形态，主题深色与背景色配色，用户不希望直接换成位图。
- 删除此前多余的备份恢复、作业提醒、连接与工具测试入口及相关代码。旧文档可能还提到这些入口，以最新源码为准。

## 5. 语音方案及本周优化

### 5.1 当前方案

- 安卓和鸿蒙均使用 sherpa-onnx `v1.12.17` + Paraformer 中英流式 INT8 本地模型，CPU 2 线程；不再依赖某厂商自带离线识别服务。
- 模型权重约 237MB，由用户在 App 下载；引擎库随应用打包。
- 云端 API 和本地模式分开展示设置。本地模式显示模型与热词，云端显示 API 配置。
- 当前“热词”实为识别后的候选替换，不是 Paraformer 解码热词增强。
- 移除了旧的 20 UTF-8 字节、100 条限制，以及无依据的其他截断。保留规范化、至少 2 字符、去重等校验。
- 热词可添加、搜索、删除，不提供编辑；输入行有加号，列表最多显示 5 行，之后滚动；只留一句功能说明。

### 5.2 启动加速的实际实现

1. 用户进入可见的学伴页面、本地模式且模型已下载时，异步提前加载模型，不提前开启麦克风。
2. 原生端缓存识别器，同一模型目录复用；每次录音创建独立识别流，结束只关闭该流，避免串音频/转写。
3. 共享运行时合并进行中的加载、串行控制操作，取消后拦截过期启动。
4. 离开聊天、进入设置或后台时释放缓存；回到聊天/前台按需准备。

对应文件与函数：

- `entry/src/main/ets/components/ChatComposer.ets`：`prepareLocalModel()`、`updateActivePage()`、`releaseModel()`，约 67 行起。
- `entry/src/main/ets/services/LocalSpeechSession.js`：`createLocalSpeechRuntime()`，合并 prepare、管理会话及 release。
- `entry/src/main/ets/services/NativeSpeechLoader.js`：单例运行时和平台分发。
- `entry/src/main/cpp/local_speech.cpp`：`LoadModel()`、`cachedModel`、独立 `Session`，鸿蒙 NAPI 异步执行。
- `.arkui-x/android/app/src/main/java/com/hdukk/studyhelper/LocalSpeechBridge.java`：`loadModel()`、缓存与会话引用，单工作线程执行。
- `entry/src/main/ets/services/SpeechLifecycle.ets` 与 `entry/src/main/ets/entryability/EntryAbility.ets`：前后台准备/释放。
- Index 向 ChatScreen/ChatComposer 传 `active`，避免隐藏但仍挂载的聊天页错误加载或释放模型。

**性能证据**：鸿蒙模拟器首次点击到 UI 显示录音中，旧版约 11.6 秒，预加载完成后约 2.3 秒；第二次约 3.35 → 2.17 秒。缓存后的原生开流日志为 1ms。初次预加载自身仍约 5.9 秒；这些包括自动化操作和 UI 检测开销，不能说模型冷加载变成 1ms，也不能承诺真机相同。

缓存使用前台内存换等待时间，模型本身与识别准确率没有因该优化改变。

详细说明见 `docs/speech-paraformer-2026-11-19.md`。本地证据目录 `.local/` 不应直接提交；包括 `speech-startup-final.txt`、baseline、build/test 日志等。

## 6. 构建与验证

最近功能提交时：**534 项自动测试通过，Android APK 与签名 Harmony HAP 构建通过**。这不是 11月27日重新跑的结果；本次翻译注释只执行了运行包一致性和 diff 检查。

DevEco：`F:/IDE/DevEco Studio`。直接构建先保证进程环境：

```powershell
$env:DEVECO_SDK_HOME = 'F:/IDE/DevEco Studio/sdk'
& 'F:/IDE/DevEco Studio/tools/node/node.exe' 'F:/IDE/DevEco Studio/tools/hvigor/bin/hvigorw.js' --mode module -p module=entry@default -p product=default -p requiredDeviceType=phone assembleHap --analyze=normal --parallel --incremental --daemon
```

原生语音依赖不入库，新检出或缺库时先运行：

```powershell
./scripts/prepare-local-speech-runtime.ps1 -Platform Harmony
# 可选 Android 或 All
```

- Harmony 输出：`entry/build/default/outputs/default/entry-default-signed.hap`。
- Android：`./scripts/build-android-debug.ps1`，输出 `.arkui-x/android/app/build/outputs/apk/debug/app-debug.apk`；最近构建为已有 x86_64 配置，不要宣称已验收所有 ABI。
- 不要同时运行 Android clean 构建与 Harmony 构建，会影响共享输出。
- 测试：收集 `scripts/test-*.mjs`，以 `node --test` 执行。
- HDC：`F:/IDE/DevEco Studio/sdk/default/openharmony/toolchains/hdc.exe`；上次使用 `127.0.0.1:5555`，实际是模拟器，不能据 DevEco 名称认定物理 Pura。
- 包名 `com.hdukk.studyhelper`，覆盖安装用 `hdc install -r` 保留数据。
- CLI UI 辅助脚本 `scripts/persistence-smoke.ps1`，支持 `-FunctionsOnly`。
- 日志标签过滤：`hilog -x -T StudyHelperSpeech`；不要把 `-t` 当标签过滤。

已知环境问题：

- `DEVECO_SDK_HOME` 无效会在 0 个任务时失败；修改环境后要停 daemon/重启 IDE 使其继承。
- `SignHap` 曾因证书过期失败，并非源码编译错误；不要仅凭“格式不正确”的外层报错判断证书格式变了。
- 之前换发证书记录为 2026-11-18 10:40:34 至 2027-11-18 10:40:34 CST；需要回答当前日期时重新读取证书确认。
- 最近完整 clean 编译记录剩 12 条系统能力兼容警告，涉及音频和输入控制器，不等于构建失败。增量 UP-TO-DATE 不重新列警告；在“构建输出”查看，非“构建分析器”。
- `.idea/.name` 曾误变成日志名，已恢复 `StudyHelper`，不要再为查看日志改项目名称。

## 7. 下一阶段需求：学习辅导，尚未实施

**用户明确纠正：学习辅导与错题本完全独立。不要把学习辅导设计成错题回顾。需求分析要求极简。**

目标是用户通过与 AI 问答学会知识点。已讨论的简要流程：

> 用户表达学习意愿 → 确认目标与基础 → 通俗讲解、举例、互动提问 → 检查理解并调整讲解 → 总结或继续。

尚未授权实现，入口、状态存储和具体教学机制均需后续任务确定。

用户问“加网页搜索是否就是 Agent”，已解释：仅固定搜索后总结属于带搜索问答；AI 围绕学习目标自主判断是否搜索、选择工具、评价结果并根据用户反馈调整教学，才体现 Agent 工作闭环。网页搜索不是成为 Agent 的必要条件，也不是装上即完成。**目前未接入网页搜索工具。**

## 8. 错题本：另一个独立的未来方向

用户最初提供的参考要求：

- 在原四个主界面中，介于作业和聊天之间增加错题本。
- 可手动上传作业图片；尝试读取学习通已做错的题目界面；后续接入 AI 问答产生的错题。
- 具有上传日期、上次做错日期等属性。
- 核心是 AI 根据遗忘曲线、难度等因素安排回顾和出题。

此前助手给过较长建议（独立练习记录、用户确认、FSRS 等），**未被用户确认为实施需求，不要据此直接开发或认定已选 FSRS**。用户随后的极简需求要求针对学习辅导，而不是继续扩展错题本。

## 9. 新对话建议起点

先读取本文、`git status` 与当前相关源码，保留未提交改动。等待用户新任务：若是学习辅导，维持与错题本独立；若是提交，明确纳入中文注释与本文，审查个人签名配置等预存改动，不进行无关清理或桌面自动化。
