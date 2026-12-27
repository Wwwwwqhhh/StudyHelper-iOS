# StudyHelper

StudyHelper 是一个基于 ArkUI-X 的跨端 AI 学习助手项目，目标是通过一套 ArkTS 代码生成 HarmonyOS、Android 和 iOS 应用。

当前仓库包含 **可交互界面、云端文本问答、本地/云端语音输入、受限课表导入 Agent、学习通作业同步，以及本机会话/作业/课表/错题本持久化**。共享 ArkTS 页面默认打开学伴，底部依次是“学伴、课表、作业、错题本”。错题本支持科目夹、原图/文字录入、自行作答批改及间隔回顾，新增设备交互待人工验收；AI 问答来源仅预留本地接口，学习通错题为实验性当前页读取。未配置模型时保留原型流程和本地规则导入；配置兼容接口、密钥并启用课表工具后，学伴可发起真实导入卡片，未知教务页面可经授权由 AI 读取、校验并生成待确认课表。iOS 已接入原生适配，仍需用 Xcode 构建并在设备上验证。

当前实现、后续计划和技术参考见 [项目文档索引](docs/README.md)。最新学习通模型 Agent、本机完成标记、时间与排序见[升级记录](docs/docs_old/chaoxing-homework-agent-upgrade-2026-11-04.md)；此前确定性同步与 v5 数据改造的双端实测见[开发记录](docs/docs_old/chaoxing-homework-development-2026-11-04.md)。新版已构建，尚待设备验证。

## 当前完成状态

| 内容 | 当前状态 |
| --- | --- |
| 五个主页面、公共组件、作业清单与模拟对话 | 已实现，作业支持增删改查、三态、发布时间/截止时间原文和已完成得分；错题本新增交互待人工验收 |
| 学习通作业 Agent | 设置页登录，模型根据请求选择当前课表课程、调用同步和查询工具、检查结果；支持任务进度恢复，成功课程自动保存，失败保留旧数据。新版尚待设备验证 |
| HarmonyOS HAP / Android APK | 已有成功构建与模拟器验证记录；2026-10-11 修复 Android 空资源白屏并验证 x86_64 冷启动，仍需真机与更多 GPU 环境扩测 |
| Android Studio 运行配置 | 已提供 `StudyHelper Android`，绑定应用模块；Gradle 构建前自动准备 ArkTS 资源并校验完整性 |
| 云端文本问答 | 已接入 OpenAI Chat Completions 兼容协议；回看历史时恢复最近六轮成功问答上下文 |
| 课表 Agent 与真实工具 | 已接入导入导航卡片、受限页面读取与候选校验；保存须用户原生确认。作业确认卡片仍为固定演示 |
| 模型连接设置 | 已实现，可在 App 内填写 URL 和密钥、获取模型并点击保存；运行时配置与密钥分开 |
| 会话历史本地持久化、历史列表 | 已实现，原生关系型数据库保存；支持切换、分页回看和确认删除；两端模拟器已验证 |
| 教务网页课表导入 | 正方、强智及其他教务系统 AI 通用识别；保留本地规则路径；每次滚轮选择日期，确认后保存一份当前课表 |
| Android / HarmonyOS 语音输入 | 已接入按需下载的 Paraformer 本地识别与自定义云端转写；结果追加到可编辑草稿；真机录音效果仍需验收 |
| 语音朗读（TTS） | 设置中的朗读改为按需下载 MeloTTS 模型后在本机合成。HarmonyOS / Android 连续语音聊天使用本地朗读，iOS 本地试听仍需 Xcode 和设备验证 |

## 错题本（2026-11-27）

在作业与学伴之间进入错题本，按科目创建错题夹；夹内可录入文字、相册原图或拍照，填写标题、参考答案及备注。题目支持三类时间排序、重新作答与用户自行批改；回顾使用基于 SM-2 的二档调度。删除/清空有确认弹窗，清空包括学习通夹及全部关联记录和本地图片副本，不删除相册原图。五个主页面根层均支持两秒内再次返回退到后台。

首次运行含初始示例的版本时，会额外建立“示例·数学 / 示例·物理 / 示例·英语”三个手动夹、共 6 道错题，覆盖文字、图片、图文、长标题、空答案备注和不同历史时间，均可立即回顾。已有个人错题保留。示例可逐夹删除，也可通过根页面“清空”移除；清空后重启不会自动补回。

存储、答题状态、回顾算法、业务控制器和页面组件独立，便于后续调整 UI。AI 问答只提供[本地接口与调用说明](docs/docs_new/wrong-question-notebook-api.md)，尚未接入学伴。学习通入口尝试读取用户手动打开的已批改页面，遇到未知页面结构、加密字体或缺少逐题判分时拒绝猜测；真实站点兼容性与两端设备交互待人工验证。测试与验收步骤见[错题本交付记录](docs/docs_new/wrong-question-notebook-verification-2026-11-27.md)。

最新 UI 将改名/删除移至根页面卡片三点菜单，时间选择与升降序合为分段控件，按钮采用统一图标样式。提交后弹出半屏“我的回答 / 参考答案”对照面板，在面板内自行批改，关闭后可继续核对；详见 [UI 调整与验收](docs/docs_new/wrong-question-notebook-ui-2026-11-27.md)。

后续调整：新建/改名的名称错误在弹窗输入框下提示；错题备注在详情与回顾中均可编辑并自动保存。回顾包含夹内全部题，按 SM-2 回顾时间、难度形成固定顺序，直接逐题完整展示；可在未提交或未批改时下一题、点击 `n/m` 跳页，本轮跳回保留答题草稿和待批改回答。回顾页没有夹页面底部切换栏，返回后回到夹内列表。详见[逐题回顾与自动保存验收](docs/docs_new/wrong-question-review-pages-2026-11-27.md)。

单题删除：错题卡片右侧三点 → 删除 → 确认；永久移除该题及答题记录，清理本地图片副本，夹、其他题和相册原图保留。共享图片按引用检查，删除失败事务回滚。最新包与步骤见[单题删除交付](docs/docs_new/wrong-question-delete-2026-11-27.md)。


## 语音输入（2026-11-19）

在学伴输入框点麦克风即可开始录音，再点一次停止。录音状态直接显示在输入框内，首次使用时先申请麦克风权限，单次最长 30 秒。通过右上角“设置 → 语音识别设置”可更改默认识别方式，初始为 Paraformer 本地识别，首次使用需在当前输入区或语音设置中下载约 237 MB 模型，进度与错误直接显示在页面内。模型下载完成后可离线使用。录音中实时显示累计识别文字；云端模式在本地模型已下载时提供本地预览，停止后以云端最终结果追加到草稿。超过 300 字时可先精简再追加。发送前仍可编辑。云端转写使用手动填写的完整接口地址。API Key 可单独填写，留空时可复用同源聊天密钥。取消、离开聊天或退到后台会停止录音并取消请求。Android 构建会自动准备语音运行库；HarmonyOS 构建前执行 `./scripts/prepare-local-speech-runtime.ps1 -Platform Harmony`。模型权重不随安装包分发，未安装 FunASR。实现与验证范围见 [Paraformer 本地识别](docs/docs_new/speech-paraformer-2026-11-19.md)。

## 代码分工

`pages/Index.ets` 负责响应式状态、生命周期、导航和页面装配；课表、作业、模型设置、聊天发送及会话管理分别放在 `application/` 下的五个模块中。课表数据库逻辑由 `CourseScheduleStore` 承担，与 `StudyRepository` 共用 `StudyDatabaseAccess` 的串行队列和事务。维护入口及验证方式见 [代码职责拆分](docs/docs_old/code-organization-2026-10-30.md)。

重构前后的两端模拟器启动、内存、原生数据库及功能行为结果见 [运行实测报告](docs/docs_old/runtime-benchmark-2026-10-30.md)；本次拆分未显示一致的运行性能提升。

## 学伴问答

学伴普通问答默认给出更具体的解释、操作步骤和相关例子；解题包含关键计算与易错点，学习计划给出任务和完成标准。用户要求简短时仍按要求回答。普通聊天的输出预算从 1024 提高至 3072 tokens，为详细回答留出空间；课表识别预算和模型配置不受此项调整影响。未配置模型时仍为预设演示回复。

学伴回复中的数学公式使用随包提供的 KaTeX 本地排版，支持 `\(...\)`、`\[...\]`、`$...$`、`$$...$$`，无需联网加载公式脚本或字体。历史消息重新打开后同样适用；长公式可左右滑动，超长回答可在消息内上下滑动，无法解析时保留原文。代码示例中的公式标记不参与排版，聊天存储和发送给模型的原文保持不变。实现与测试见 [公式显示修复](docs/docs_old/chat-math-rendering-2026-10-30.md)。

## 课表 AI 识别可靠性（2026-10-29）

课表识别使用独立等待预算：单次模型请求默认最多等待 120 秒（已有更长配置保留），整个任务最多 5 分钟；普通聊天连接配置不变。区分超时、地址解析、连接、证书、认证、限流和模型响应错误；失败后由用户主动重试，不自动重复付费请求。

首次目录工具同时读取有界原文，模型可直接提交已完整读取的小快照；较大快照支持一次请求读取多个区域。每个工具结果仍最多 30 个节点、12 KiB，候选仍须通过原有字段、证据和覆盖校验，最多两次修正，不自动保存。实现、回归和原 20 次任务的前后对比见 [识别可靠性验证](docs/docs_old/course-recognition-reliability-2026-10-29.md)。

## 课表定位与日期选择（2026-10-29）

从其他主页面、设置或导入页返回课表时，重新定位到当前教学周和当天；停留在课表内的手动周次选择不受 30 秒时钟刷新影响。开学前或超出 60 周时仍显示真实当前日期和范围状态。开学日期改为年月日三列滚轮，支持 1900—2200 年，首次默认今天，确认后生效；取消、遮罩及系统返回均保留原值，日期改变后需重新确认替换课表。

## 设置与导入页整理（2026-10-28）

右上角齿轮打开设置，可编辑上课时间和配置 AI 连接。清除当前课表位于课表页顶部。首页不再显示“未导入”和顶部模式徽标。导入页把后退、刷新、网址和前往收进同一条地址栏，底部保留读取课表。

网址、网页加载、识别、候选校验、日期及保存失败等提示统一使用可关闭弹窗；候选提示可以再次打开查看。关闭弹窗不会解除错误阻止保存的校验条件，也不会替用户确认替换课表。验证记录见 [设置与导入页验证](docs/docs_old/settings-import-ui-verification-2026-10-28.md)。

## 课表 Agent 与其他教务系统（2026-10-27）

本轮新增“右上角设置 → 编辑上课时间”：首次启动和旧版迁移时提供默认作息，前八节与参考图一致，之后按 45 分钟课程、5 分钟课间顺延至第 17 节 22:45—23:30。可修改名称、固定时长、每节起止时间及末尾节次数量；保存后课表按本机时间表显示，并保留明确节次。输入校验使用 00:00—23:59 的 24 小时制，禁止跨日、倒序和重叠。实现与本轮样例说明见 [时间表及新样例验证](docs/docs_old/course-times-verification-2026-10-27.md)。

原有 19 份测试 HTML 已全部删除并重新生成，地址保留兼容；新页包含课程详情、教学班、课程号、考核方式、学时及学分，覆盖单双周、`1-5周,7-10周`、`1-5周,8-17周` 和不连续节次。使用 `node scripts/generate-course-fixtures.mjs` 可重建这组匿名样例，入口为 `http://127.0.0.1:18765/portal.html`。

现有纸色与森林绿界面保持，新增能力接入同一“学伴”、导入页、模型连接和 `studyhelper.db`。最新实现见 [LangGraph 课表实施与验收](docs/docs_old/langgraph-course-implementation-2026-11-03.md)；早期整页自动定位、254 项回归和已有安卓/鸿蒙设备上的运行结果见 [整页识别验证](docs/docs_old/course-agent-fullpage-verification-2026-10-27.md)。初版八种布局的真实模型比对及保存验证保留在 [初版记录](docs/docs_old/course-agent-verification-2026-10-27.md)。

1. 在“设置 → AI 连接设置”填写接口、密钥并选择模型。随后进入“设置 → AI 工具权限”，开启“允许学伴调用工具”和“导入课表”。四项权限可独立设置，修改即保存；保存失败时恢复原状态。查询作业关闭时，普通聊天也停止自动附带本地作业上下文。
2. 对学伴说“帮我导入课表”。未授权时会提示到“设置 → AI 工具权限”开启相应权限。模型提出工具调用后，出现“去导入课表 / 暂不导入”卡片；确认后打开导入页，读取和保存仍分别确认。原课表页的手动入口继续保留。
3. 输入网址页提供“新版正方”“强智网页版”“其他教务系统（AI 通用识别）”三个并列选项，不确定品牌时可直接选第三项。
4. 用户自行登录、处理验证码、选择学期并进入完整课表，再点击“读取课表”。登录期间不运行导入采集或该任务模型循环。
5. 第三项先做一次本地规则匹配。已有规则完整成功就进入预览，不上传课程；否则扫描当前整个已加载页面（包含屏幕外内容），自动筛出课表区域及必要表头/图例，展示只读定位结果，无需点选网页或勾选区域。
6. 确认当前为完整学期课表，点击“允许本次 AI 识别”后才上传自动整理的快照。模型通过工具读取并判断是否符合课表特征；本地校验失败可据原文补读或最多修正两次，仍不足则停止并显示原因。
7. 校验通过后查看原文依据与课程预览，每次重新选择开学日期；有旧课表时确认替换，再点“确认保存”。不会因模型说“已完成”而直接写入。成功后更新原学伴卡片，重启仍可在课表页使用。

可处理有足够文字/结构的表格、列表、DOM 网格和部分允许访问的框架。完全未提供周次的课程可进入预览，用户需用起止周滚轮明确选择后才可保存；已有周次与单双周限制仍按原文校验，不能用手选范围覆盖。图片/Canvas、跨域受限框架、未读分页、单周视图、缺节次等场景会明确失败，不猜测全学期、不保存部分结果。单次快照上限 256 KiB，每块工具结果约束在 12 KiB，模型/工具推进有上限。没有可靠作息时只保存节次。

新增匿名 HTML 位于 `scripts/fixtures/course-import/generic-*.html`，包含换序表格、合并单元格、列表、不连续节次、网格、同格多课、全局周次图例及缺字段/分页/隐私哨兵负例。整页识别新增 `generic-portal-table.html`（课表、成绩表、通知混排，课表位于屏幕下方）、`generic-detail-table.html`（理论/实验两张课程明细表）、`generic-nested-table.html`（嵌套布局表格），由现有本地 fixture 服务提供，不打包进 App。

```powershell
node --test scripts/test-ai-config.mjs scripts/test-ai-chat.mjs scripts/test-ai-connection.mjs scripts/test-ai-runtime-store.mjs scripts/test-course-import.mjs scripts/test-study-storage.mjs scripts/test-course-agent.mjs
node --test scripts/test-course-agent-browser.mjs
```

浏览器测试使用 Playwright 与本机 Edge；可通过 `STUDYHELPER_TEST_NODE_MODULES` 指定依赖目录。真实模型测试脚本 `scripts/course-agent-real-model.mjs` 仅从 Git 忽略的本地凭证文件或 `STUDYHELPER_TEST_CREDENTIAL_FILE` 读取连接，默认只上传匿名样本，不输出密钥。复用已有设备时使用 `course-agent-fullpage-smoke.ps1` 检查自动定位、取消和规则预览，该脚本不保存课表；初版 `course-agent-smoke.ps1` / `course-agent-real-smoke.ps1` 会执行保存，仅用于明确的匿名数据环境。模拟模型、桌面真实模型和手机真实模型验收分别记录。

## 本地规则导入与历史验证（2026-10-20）

本轮 199 项逻辑测试通过，Android 与 Harmony 各通过 38 项匿名样本断言和 3 次进程冷启动；最终重建覆盖安装后各再通过 4 项检查。截图、构建签名及未覆盖范围见 [课表导入验证记录](docs/docs_old/course-import-verification-2026-10-20.md)。杭电真实登录后的读取仍待用户参与验收。

支持新版正方的常见个人课表接口、强智的常见 `#kbtable/.kbcontent` 网页模板，不承诺所有学校、旧版/定制版和跨域 iframe 都兼容。只提取课程，不自动登录、识别验证码、抓取成绩或修改教务数据；不需要后端或模型密钥。当前不增加 OCR、文件导入、课程手动编辑、多学期管理。

### 操作步骤与按钮

1. 在课表页点击“从教务网站导入课表”，本地规则路径选择“新版正方”或“强智网页版”。第三项流程见上文。
2. 输入学校的统一认证、门户或教务网址，点击“前往”。杭电可以点击“填入杭电统一认证入口”，再点击“前往”。
3. 用户自行登录、完成验证码；杭电从融合门户点击教务入口，进入**个人课表**，选择正确学年/学期。账号和密码不交给学伴或开发者。
4. 底部“后退 / 刷新 / 读取课表”属于 App，不随网页跳转消失。“读取课表”在网页加载/读取时禁用，读取成功打开预览，不立即覆盖数据。
5. 核对课程、教师、教室、星期、节次和周次，**每次用年月日滚轮选择开学日期**。首次打开滚轮默认定位北京时间的今天，点击“确定”才写入本次日期，取消不改变原值；有旧课表时还需点击“确认替换当前课表”。
6. 点击“确认保存”后原子替换本机当前课表；失败保留旧课表和预览草稿。返回网页可以继续核对，关闭/取消不保存。

右上角齿轮进入设置页，集中提供“学习通”“编辑上课时间”“AI 连接设置”和“语音识别设置”。课表页顶部的红色垃圾桶在导入图标左侧，未导入时禁用，已有课表时点击需再次确认。成功清空课程、导入信息及开学日期后，重启仍保持未导入状态。取消或数据库写入失败时保留原课表，不影响作业、会话和模型设置。

例如开学日期为 **2026-09-09（周三）**，第 1 教学周是 09/09—09/13，第 2 周从 09/14（周一）开始。不会把填写的周三改成周一；09/07、09/08 即使在周选择中可见，也不显示课。课表的当前日期按北京时间计算；课表提供周一至周日和 1—60 周切换。支持分段周次、单双周、非连续节次拆分、完全重复安排去重及重叠提示。缺少课程名/星期/节次时阻止整批保存；周次完全缺失时允许预览，但必须由用户选择适用起止周后才能整批保存，不猜测“1—2 节”或“全学期”；没有学校作息时只显示节次，不伪造几点上课。

无周次课表的实现与验证见 [无周次课表导入](docs/docs_old/course-missing-weeks-2026-10-30.md)。

### 数据、安全与适配边界

- 仅在用户点击读取后运行适配脚本；新版正方读取当前页明确的学年/学期，用当前 Web 会话发同源课表请求；强智读取页面/同源框架的表格。不读登录输入框，不暴露原生 JavaScript 对象给任意网页。
- 保存后的课程只进应用私有数据库，不自动上传云端模型；DB 来源仅保存 origin，不保存完整 SSO 网址、票据或网页原文。浏览器的 Cookie/网页存储由系统 WebView 管理，可能在关闭后保留，**不等于浏览器无痕模式**。不要分享真实登录后的原始调试日志或抓包。
- HTTPS 不跳过证书校验。为兼容用户明确输入的 HTTP 教务网址，Android 允许 WebView 明文网络；HTTP 页面会提示风险。优先 HTTPS，勿在不可信网络输入密码；模型 API 的 HTTPS 校验规则不变。
- 本机 ArkUI-X SDK 26.0.0.28 尚不支持所需的跨端新窗口接口，当前将常见 `target="_blank"` 链接及 `window.open(url)` 转为当前 Web 会话内跳转。先开空窗口再写内容、复杂表单新窗口等流程未覆盖；遇到问题可直接在地址栏进入教务/课表网址，不能据此承诺杭电完整 SSO 已通过。
- 只保存一个当前课表。读取空课表、非课表页、格式错误、超限或取消均不能清空旧课表。开始新一次导入不沿用上一次的日期。
- 参考 MIT 项目 [baoozak/timetable](https://github.com/baoozak/timetable/tree/e4b57dfa63359320ad0642aaf8c1f703e9236101) 的导入交互和正方/强智提取思路，采用独立结构化 JSON、类型校验与 SQLite 保存。完整许可及复用范围见 [第三方声明](THIRD_PARTY_NOTICES.md)。Sleepy 仅作交互参考，未复制 GPL 代码。

### 可复现的匿名样本测试

先启动并安装最新 Android/Harmony 应用，仅在无个人课表的本地测试模拟器运行。脚本会导入并替换匿名课程，**不应用于真实个人课表设备**，也不会卸载、清除应用数据、修改密钥或请求模型。

在项目根目录开一个终端启动本机测试网页：

```powershell
node .\scripts\course-import-fixture-server.mjs
```

另一个终端使用自己的 adb/hdc 路径配置端口反向映射，再执行 PowerShell 7 脚本：

```powershell
& "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe" -s emulator-5554 reverse tcp:18765 tcp:18765
& "自己的 hdc.exe 路径" -t 127.0.0.1:5557 rport tcp:18765 tcp:18765
pwsh -NoProfile -File .\scripts\course-import-smoke.ps1 -Platform Android -Serial emulator-5554
pwsh -NoProfile -File .\scripts\course-import-smoke.ps1 -Platform Harmony -Serial 127.0.0.1:5557 -DeviceToolPath '自己的 hdc.exe 路径'
```

测试页面不打包进 App，仅由绑定 `127.0.0.1` 的本地服务提供。匿名假会话 Cookie 用于验证正方同源接口请求，与学校账号无关。测试覆盖新窗口链接、固定导入按钮、正方接口/强智 DOM、日期必填与非法日期、自然周/单双周、周末、明确替换、进程重启恢复、非课表错误和旧数据保留。结束后测试模拟器保留匿名课表，关闭服务后可移除自己创建的端口映射。

逻辑回归：

```powershell
node --test scripts/test-course-import.mjs scripts/test-study-storage.mjs scripts/test-ai-config.mjs scripts/test-ai-chat.mjs scripts/test-ai-runtime-store.mjs scripts/test-ai-connection.mjs
```

清空功能新增 3 项逻辑回归，当前合计 202 项通过，包含仅删除课表、失败回滚、队列串行化及清空后再次导入。使用同一匿名网页服务及端口映射，可运行 `pwsh -NoProfile -File .\scripts\course-clear-smoke.ps1 -Platform Android -Serial emulator-5556`；默认模式必须在**没有已保存课表**的测试模拟器上运行，只导入并清除本次匿名样本，已有课表时直接中止。对含个人课表的模拟器，只能增加 `-CancelOnly` 验证取消流程，不执行确认清空；鸿蒙需同时指定自己的 `-Serial` 和 `-DeviceToolPath`。

## 界面原型：课间

“课间”是这版界面的展示主题，不改变项目名 StudyHelper 或包名 `com.hdukk.studyhelper`。采用暖白纸面、松绿书签和秋日黄，搭配课程时间轴、手账式作业卡片和学伴对话。

无需配置模型 Key，也无需启动后端，即可构建和体验本轮界面。

模拟器实际运行截图：[课表](docs/docs_old/screenshots/prototype-schedule.png)、[作业](docs/docs_old/screenshots/prototype-tasks.png)、[学伴](docs/docs_old/screenshots/prototype-chat.png)、[作业确认卡片](docs/docs_old/screenshots/prototype-confirmation.png)。

### 页面与按钮说明

| 页面 / 位置 | 按钮或交互 | 当前实际行为 |
| --- | --- | --- |
| 全局底部导航 | 学伴 / 课表 / 作业 / 错题本 | 切换四个页面，当前入口高亮；切页不清空已保存记录 |
| 全局右上角 | 调节图标 | 打开原型说明，说明本地数据、模拟对话边界和 iOS 状态 |
| 原型说明 | 恢复示例作业 | 重置原始 3 项示例作业，不删除个人作业、会话或模型配置 |
| 课表 | 上一周 / 下一周、周一至周日日期按钮 | 按开学日期、自然教学周、星期和单双周筛选已导入课程；没有课时显示空状态 |
| 课表 | 从教务网站导入课表 | 始终保留，用于首次导入或重新导入替换；选择教务类型 → 手动登录网页 → 读取课表 → 预览并选择本次开学日期 → 确认保存 |
| 课表 | 导入图标左侧的红色垃圾桶 | 未导入时禁用；二次确认后原子删除课程、导入信息和开学日期；取消或失败保留旧课表，不影响作业、会话和模型配置 |
| 课表 | 课程卡片 | 打开课程详情 |
| 课程详情 | 为这门课记一项作业 | 打开添加面板，预填“课程名 + 学习任务”标题 |
| 作业 | 全部 / 未完成 / 待批阅 / 已完成 | 筛选本机作业，支持名称或课程搜索；待批阅不计入待完成数量 |
| 作业 | 作业左侧圆圈 / 勾选框 | 学习通同步项不可勾选。手工未完成及待批阅项直接打开评分框，可跳过，未评分归待批阅，已有得分不可清空 |
| 作业 | 右上角加号 | 打开添加作业面板 |
| 添加作业 | 标题输入框 | 可输入最多 60 个字符；空白标题不能提交 |
| 添加 / 编辑作业 | 课程 / 发布时间 / 截止时间 | 课程最多 60 字；每项时间一行展示日期与时分，先滚动选择日期，再选择时间，确定后更新草稿，取消不改值。未完成项在截止 12 小时内或逾期时标红 |
| 添加作业 | 加入学习清单 | 写入本地数据库，成功后关闭面板；失败保留草稿 |
| 作业 | 编辑 / 保存修改 | 手工作业可编辑名称、课程、时间并补填得分；已有得分不可清空，确认后不可回退未完成。同步项仅可查看和删除 |
| 作业 | 红色垃圾桶 / AI 导入图标 | 确认后清空所有分类作业，保留课表与历史；AI 导入图标同步本学期学习通作业 |
| 课表 | 顶部日期范围 / 导入图标 | 显示开学日期至最后有课教学周的周日；右侧图标进入教务课表导入 |
| 编辑作业 | 删除这项作业 | 二次确认后删除；取消不修改作业 |
| 作业 | AI 导入图标 | 直接切至学伴并发送“同步本学期学习通作业”，对话内展示进度、必要登录和课程确认，结果保存至原对话；不打开独立同步页 |
| 学伴 | 文本输入框 + 发送 / 键盘提交 | 可输入最多 300 个字符；展示用户消息，约 650 ms 后生成预设回复，期间显示整理状态并禁用发送按钮 |
| 学伴 | 你可以做什么 | 发送能力咨询，由 AI 解释知识问答、课表导入、查询及学习通同步；专门出题流程及 AI 自动收集错题待开发，模拟模式有明确标注 |
| 学伴 | 输入框左下角的加号 | 每次可选一份图片、PDF、Word、PowerPoint 或 UTF-8 文本。图片发送前检查模型能力，自定义接口可通过模型列表的 `input_modalities` 或配置中的 `supportsImageInput` 声明。Word 和 PowerPoint 使用千问文档接口。图片和文档最多 8 MiB，本地历史显示附件图标、文件名和提问。文本附件最多 1500 字符，正文保存在本地会话。 |
| 学伴 | 回答气泡 | Markdown 正文与数学公式都在原生组件中排版；公式本地转换并缓存，遇到不支持的公式可手动打开兼容排版 |
| 学伴 | 输入框右下角的模型名称 | 显示当前会话使用的模型；切换模型请前往右上角设置内的“AI 连接设置” |
| 学伴 | 确认添加 | 模拟添加“数据库实验报告”，同步作业列表和待办计数；仅点击确认才添加 |
| 学伴 | 取消 | 取消当前待确认作业，不修改作业清单 |
| 学伴 | 右上角加号 | 保存旧会话并新建会话，旧消息和待确认状态仍可从历史打开 |
| 学伴 | 历史会话 | 查看本机历史列表，打开或二次确认删除会话；删除会话不删除已添加作业 |
| 学伴 | 加载更早的消息 | 每次读取更早的 50 条，完整历史不受发送给模型的六轮上限影响 |
| 全局读取失败提示 | 重试读取 / 重试保存 | 不覆盖原数据；回答写入失败仅重试保存，不重复请求付费模型 |
| 学伴 | 麦克风图标 | 点一下开始录音，再点一次停止，首次使用时请求权限 |
| 学伴 | 语音转写 | 识别完成后自动追加到输入框草稿，可编辑后手动发送 |
| 所有底部面板 | 关闭 / 点击遮罩 / 页面返回 | 关闭面板，不提交草稿 |
| 主页面 | 页面返回 | 关闭面板或子页；位于主页面时连续返回两次可退至后台 |

### 对话原型的边界

- 以下边界与体验流程适用于空白模型配置下的原型模式。配置真实模型后，学伴改用云端问答；聊天快捷入口为“你可以做什么”。
- 模拟课表问答提示去课表页查看；“未完成 / 还剩”问题读取当前作业数量；其他文本回复原型提示。
- 作业演示固定使用“数据库实验报告 / 10月23日周五 18:00”，不解析任意标题或自然语言日期。追问阶段的下一条消息都进入这张固定确认卡片。
- 确认卡片未处理时，新消息只提示先确认或取消，不重复新增作业。
- 新建对话不删除旧会话；模拟对话与云端问答分别保存。语音输入需确认发送；流式生成尚未接入。
- 课表默认定位到北京时间（UTC+8）的当天；课表周选择覆盖周一至周日。导入前显示空状态，不再补入示例课程。
- 会话、消息、作业、模拟确认阶段和已确认的课表保存到本机数据库，应用进程重启后恢复；正在浏览的网页、周/日选择和未提交表单不持久化。

### 快速体验流程

1. 在课表页检查空状态，通过“从教务网站导入课表”按下文流程读取课表。
2. 在课表页切换周次和七天日期，点击课程卡片核对教师、地点、节次与周次。
3. 在作业页勾选一项作业，检查“已完成”筛选和待办计数；再取消勾选。
4. 点击加号，输入一项自己的任务并添加；提交空白标题应出现提示。
5. 在学伴页点击“帮我记一项作业” → 等待追问 → 点击“周五 18:00” → 点击“确认添加”。
6. 回到作业页检查新增报告；重试流程并点击“取消”，确认不新增。
7. 点击麦克风 → 开始模拟 → 结束模拟，检查输入框中填入的固定文本，再点击发送。
8. 在原型说明中恢复示例作业，检查 3 项示例复位且个人作业和历史仍在；强制停止应用后重启，检查记录保留。

### 原型代码位置与 ArkTS 注意事项

```text
entry/src/main/ets/
├── entryability/EntryAbility.ets # 生命周期与启动入口
├── pages/Index.ets               # 主布局、跨页面状态与事件协调
├── screens/                     # 学伴、课表、作业、错题本及相关子页面
├── components/                  # 标题栏、导航、卡片、气泡、面板等公共组件
├── models/StudyModels.ets        # 课程、作业、消息、模拟回复的数据类型
├── theme/StudyTheme.ets          # 公共视觉颜色
├── mock/PrototypeData.ets        # 示例课程、作业、欢迎消息
├── models/StudyPersistenceModels.ets # 数据库端口、会话与行类型
└── services/
    ├── DemoChatService.ets      # 模拟回复与阶段推进规则
    ├── StudyRepository.ets      # SQL、事务、消息分页、会话与作业 CRUD
    ├── NativeStudyDatabase.ets  # 鸿蒙/Android 原生 RDB 适配与打开
    └── StudyHistoryContext.ets  # 从成功问答恢复有限模型上下文
entry/src/main/resources/base/media/
└── icon_*.svg                  # 本地线性图标
```

- 使用 ArkUI 的 `@Entry`、`@Component`、`@State`、`@Builder` 和 `ForEach`，不是 HTML、React JSX 或普通 TypeScript 页面。
- `Index.ets` 是唯一页面入口；`screens` 与 `components` 是通过 `import` 使用的 `@Component`，不需要分别注册路由。
- 作业、消息、输入草稿、星期选择和筛选条件由主入口统一持有。子组件使用 `@Link` 同步状态、`@Prop` 接收展示数据、类型明确的回调通知主入口；切页不创建第二份业务数据。
- 服务层只返回数据与下一步状态，不直接修改 UI。普通类字段不会自动变成响应式状态，后续添加存储或模型服务时仍需由状态拥有者更新界面。
- 课程、作业和消息使用显式接口；不使用 `any`、对象解构或对象展开来规避 ArkTS 约束。
- 自定义组件不要与 ArkUI 内置组件重名，也不要用已有组件属性名作为字段名。例如本工程使用 `StudyBadge` 和 `fillColor`，避免与内置 `Badge`、`background` 冲突。
- 修改作业时显式替换对象和数组；作业卡片 key 包含完整作业内容，消息 key 包含会话 ID 与消息状态，避免编辑后复用旧卡片或依赖嵌套对象属性的深度观察。
- 随状态变化的标题直接读取 `@State`；语音按钮通过条件渲染切换，避免 `@Builder` 按值传参后文案不刷新。
- 文本通过 ArkUI 的 `TextInput({ text: $$this.inputText })` 双向绑定状态；计时器在页面销毁时清理。
- 样式链、事件函数和数据字段保持换行、两空格缩进。后续接入真实能力时替换数据与处理逻辑，沿用已确认的视觉样式。

输入框用法可参考 [ArkUI-X 官方 TextInput 文档](https://github.com/arkui-x/docs/blob/master/zh-cn/application-dev/reference/arkui-ts/ts-basic-components-textinput.md)。

### 结构拆分后的开发位置

| 要修改的内容 | 主要文件 |
| --- | --- |
| 星期/教学周切换、课程列表和无课状态 | `screens/ScheduleScreen.ets` |
| 导入网页、地址栏、读取与预览 | `screens/CourseImportScreen.ets`、`components/CourseImportPreview.ets` |
| 导入校验、周次节次解析、自然周日期 | `services/CourseImportService.ets`、`services/CourseScheduleDate.ets`、`models/CourseImportModels.ets` |
| 作业列表、筛选、完成按钮入口 | `screens/TasksScreen.ets`、`components/TaskCard.ets` |
| 对话布局、输入框和确认卡片 | `screens/ChatScreen.ets`、`components/MessageBubble.ets` |
| 课程详情、添加作业、语音状态面板 | `components/BottomSheet.ets` |
| 导航和跨页面同步、添加或确认后的数据更新 | `pages/Index.ets` |
| 模拟回复与作业追问规则 | `services/DemoChatService.ets` |
| 数据表、事务、增删改查与分页 | `services/StudyRepository.ets` |
| 原生数据库与平台结果集适配 | `services/NativeStudyDatabase.ets` |
| 历史列表与删除入口 | `components/ConversationHistorySheet.ets` |
| 历史模型上下文恢复 | `services/StudyHistoryContext.ets`、`services/AIConversation.ets` |
| 类型、公共配色、初始示例数据 | `models/StudyModels.ets`、`theme/StudyTheme.ets`、`mock/PrototypeData.ets` |

上述源码路径均相对于 `entry/src/main/ets/`。仍保持一个 HAP 模块和一个页面入口，不更改包名与签名。业务 SQL 不放进页面，子组件不直接写数据库。

### 两端持久化回归检查

先启动对应模拟器并安装最新产物；使用没有配置云端模型的测试设备，从项目根目录执行（需要 PowerShell 7）：

```powershell
pwsh -NoProfile -File .\scripts\persistence-smoke.ps1 -Platform Android -Serial emulator-5554
pwsh -NoProfile -File .\scripts\persistence-smoke.ps1 -Platform Harmony -Serial 127.0.0.1:5557 -DeviceToolPath '自己的 hdc.exe 路径'
```

同样的命令增加 `-DemoFlowOnly` 可单独验证固定作业演示：追问/待确认跨重启恢复、取消保存、确认后作业落盘。此流程会创建并在成功结束时删除自己的测试会话与演示作业，不是测试真实 Agent。

脚本仅允许指定的本地模拟器，强制停止/重启本应用，不卸载、不清除应用数据、不修改密钥、不请求模型。创建测试会话和作业，检查历史切换、作业增删改/完成状态、确认删除及多次进程冷启动；删除仅限本次创建的测试记录。截图默认写入 `%TEMP%\StudyHelper-persistence-smoke`，可用 `-ScreenshotDirectory` 指定。旧 `prototype-smoke.ps1` 入口转为调用此脚本，不再执行会重置数据的旧流程。

脚本主要读取无障碍节点并验证交互结果，不做像素比对。即使断言通过，也需要打开截图检查画面是否真正显示；黑屏时仍可能存在完整的界面节点。此脚本不能替代冷启动、Quick Boot 恢复、真机及不同 GPU 环境的兼容性验证。

### 本地持久化设计（2026-10-11）

会话和作业使用 ArkUI-X 的 `@ohos.data.relationalStore`，在应用私有数据库目录创建 `studyhelper.db`；不是在开发电脑项目目录生成业务数据。Preferences 继续用于小量模型凭证，不把完整历史序列化进单个 Preferences 值。

| 数据表 | 保存内容 |
| --- | --- |
| `sessions` | 标题、模拟/云端模式、模型、时间、作业追问阶段和待确认状态 |
| `messages` | 会话 ID、顺序 ID、角色、文本、时间及 pending/answered/failed/interrupted 等状态 |
| `tasks` | 标题、课程、截止时间文本、完成状态及创建/修改时间 |
| `app_state` | 上次活动会话 ID，不存 API Key |
| `current_schedule` | 当前唯一课表的教务类型、来源 origin（不含 SSO 查询参数）、学期、用户选择的开学日期、导入时间 |
| `schedule_entries` | 课程名、教师、地点、星期、起止节次、明确周次集合及原始周次文本 |

- 所有读取和写入排队执行；一轮回答、确认作业、删除会话等多表操作使用事务和参数绑定。首次创建数据库时才写入示例任务，删空后重启不会重新灌入。
- 当前 schema 版本为 4，记录在 `PRAGMA user_version`；保留 v1→v2 课表升级链、v2→v3 导入动作与回执；v3→v4 增加 `course_timetable` 与 `course_period_times` 并首次填入默认时间。原有会话、作业、课表和模型设置保留。自定义时间在重启及清空/重新导入课表后继续保留。遇到未知高版本停止不安全操作，不删库。
- 每次打开会话先读最近 50 条，可加载更早消息。发送给模型只恢复最近六轮成功问答，欢迎语、失败与中断记录不进入上下文；完整历史仍保存在数据库。
- 发送前先持久化用户消息；进程退出后，未完成请求标记为中断，不自动重发。模拟作业的追问/待确认状态也能恢复，确认提交与清除待确认状态在同一事务中。
- 写入成功后才更新界面；数据库失败有提示，不悄悄改为内存成功。回答保存失败可只重试落盘；未保存的回答若进程被杀仍可能丢失。
- 数据仅在当前设备，不是账号登录或鸿蒙/Android 云同步。进程冷启动和同签名覆盖安装保留数据；卸载、清除应用数据或更换签名后不能承诺保留。
- 本轮未启用数据库加密；`SecurityLevel.S1` 不是加密开关。私有目录隔离不等于硬件安全存储；未来增加导出、备份或同步时需单独设计隐私保护。
- 更早版本只有内存会话/作业，没有可迁移的落盘业务数据；原模型配置和密钥继续沿用，数据库初始化不清除它们。

执行 `node --test scripts/test-course-import.mjs scripts/test-study-storage.mjs scripts/test-ai-config.mjs scripts/test-ai-chat.mjs scripts/test-ai-connection.mjs scripts/test-ai-runtime-store.mjs`。存储测试运行实际 SQLite 和项目仓库逻辑，覆盖 CRUD、长文本、分页、并发队列、事务回滚、中断及磁盘重开；原生适配层必须另外用上面的两端模拟器脚本验证。实际结果及边界见 [持久化验证记录](docs/docs_old/persistence-verification-2026-10-11.md)。

本轮最终验证：132 项自动化测试通过；鸿蒙 Pura 90 Pro 与 Android medium_phone 各通过 41 项界面检查和 12 次应用进程冷启动，签名 HAP/APK 均已重新安装运行。已查看编辑和待确认状态截图；没有把模拟对话当成新的真实云端调用验证，也没有将 iOS 或真机标记为通过。

### 结构拆分验证记录（2026-10-08）

- 主入口 `Index.ets` 从 1124 行拆分为 332 行；四个界面、公共组件、类型、主题、模拟数据及对话规则各自归位，仍只有一个 `@Entry`。
- `ace build apk --debug --target-platform x86_64` 与 `ace build hap --debug` 均成功，签名 HAP 已生成；没有改变包名、签名配置或平台工程。
- Android `medium_phone` 模拟器完成 37 项 UI 回归断言，覆盖原有流程及跨页面状态同步；可通过上面的仓库脚本重复检查。
- 鸿蒙 `Pura 90 Pro` 模拟器已安装并运行新 HAP，完成 29 项针对性 UI 断言，包括星期选择保留、课程详情预填、添加作业和首页计数、对话确认/取消、切页后对话保留、语音状态、新建对话、恢复示例及返回键。长对话切页后需滚动查看较后的消息，这不是历史丢失。
- 已查看两端实际界面；保留原有暖白、松绿、秋日黄风格及布局参数。本次不新增真实 AI、数据库或录音能力，iOS 仍未验证。
- 原有 `TextInputController` 能力提示及 Android 构建工具相关警告仍存在，未阻塞上述两台模拟器的构建和验证，不能据此推断所有设备均兼容。

### 提交前补充核验（2026-10-08）

- 再次执行 `ace build hap --debug` 和 `ace build apk --debug --target-platform x86_64`，均构建成功；使用的是本机已有的开发签名，不向仓库提交签名材料。
- 核对 19 个主 ArkTS 文件、47 个相对引用和唯一 `@Entry`，未发现缺失引用或循环依赖；README 的本地文档与截图链接均存在，回归脚本语法和共享 Android 运行配置检查通过。
- 本轮没有重新安装产物或执行模拟器关闭/恢复对照实验，未将黑屏问题标记为已解决。最终 APK 的原生库仍为 ARM，详见 Android 已知问题；构建成功不等于图形兼容性验证通过。

### 原型初次验证记录（2026-10-03）

- `ace build apk --debug --target-platform x86_64` 成功；APK 已安装并运行于 Android API 36 的 `medium_phone` 模拟器（`emulator-5554`）。
- Android UI 冒烟检查的 27 项断言全部通过，覆盖页面切换、星期筛选与标题刷新、无课状态、课程详情、添加作业、空标题校验、完成切换、首页计数、对话追问、确认/取消、语音模拟、重置及返回键。
- `ace build hap --debug` 成功，生成 `entry-default-signed.hap`。本轮没有连接鸿蒙设备，因此尚未验证新界面在鸿蒙设备上的显示与操作。
- 当前仍有 `TextInputController` 设备能力提示及原工程的 AndroidX、Build Tools、Manifest 等警告；它们未阻塞本轮构建，不代表所有设备兼容性已经验证。
- iOS、真实模型请求、数据库持久化、ASR/TTS 不在本轮验证范围内。

## 通用模型配置模板

默认连接资料放在 [`entry/src/main/resources/rawfile/ai-config.json`](entry/src/main/resources/rawfile/ai-config.json)。模板不绑定任何厂家或模型，留空时仍可体验原型。它像一份通讯录：保存各个模型的连接资料，`activeProfile` 决定当前选择哪一份。也可以直接在 App 内配置，用户保存的运行时配置优先于安装包中的默认值。

### 在 App 中配置（推荐）

1. 打开 **右上角设置 → AI 连接设置**，空白模板同样显示此入口。
2. 输入 OpenAI 兼容的 HTTPS API 地址和 API Key。可以填写基础地址（如 `https://example.com/v1`），也可以粘贴以 `/chat/completions` 或 `/models` 结尾的地址；App 自动整理为基础地址。若无版本号的入口地址返回 404/405，会尝试其 `/v1/models`，成功后保存带 `/v1` 的实际基础地址；认证、限流或网络失败不会触发路径重试。例如 Tokendance 的官方基础地址为 `https://tokendance.space/gateway/v1`（[官方接入说明](https://tokendance.space/docs/alice)）。
3. 点击 **获取模型列表**。App 携带密钥请求基础地址下的 `GET /models`，解析返回的 `data[].id`，去重并按名称排列；可搜索模型名称。接口格式参考 [OpenAI 模型列表说明](https://developers.openai.com/api/reference/resources/models/methods/list)。不提供此接口的服务无法通过列表选择。
4. 点击“选择模型”展开下拉列表，上下拖动浏览未显示的模型，也可先搜索缩小范围；菜单最多占 240 vp 高度。点击支持文本对话的模型即可保存并切换，随后发送问题验证。列表返回成功不代表所有模型都支持文本对话、语音或工具调用，不会自动声明这些能力。

App 自动生成 `<Ability.filesDir>/ai-config.runtime.json`，复用通用配置格式，只写地址、模型和凭证编号，密钥另存于私有 Preferences（`ai-runtime-credentials`）。该文件位于手机或模拟器的应用私有目录，**不是开发电脑上的源码文件**。先完整写入临时文件，再重命名替换活动配置；写入失败时继续使用原模型。修改 URL 或密钥后需要重新获取列表，关闭设置会取消尚未完成的检索。

在 **右上角设置 → AI 连接设置** 点击 **清空连接配置**，可取消正在检索的模型，清空输入框、模型列表、全部已保存密钥和连接资料，并新建模拟对话。已有会话和作业不删除。App 保存显式空白的运行时配置，避免重启后恢复安装包里的个人测试地址；不会修改电脑上的源文件。若清理失败会显示提示，可再次点击重试。

配置成功会开始新会话，保留旧历史；重启和同签名覆盖安装后保留选择，卸载或清除应用数据后需重新配置。默认读取顺序是：运行时配置 → debug 个人资源配置（若有）→ 共享模板。已有运行时配置时，重新打包模板不会覆盖用户选择；需要重新在 App 内选择。鸿蒙和 Android 各自保存设置。历史会话的模式或模型与当前配置不一致时只读，点击加号创建当前模型的新会话。

### 填写和切换

1. 在 `profiles` 的一份配置中填写供应商、协议、基础地址、模型名与凭证编号。复制这一份可以增加其他模型；每份 `id` 必须唯一，`displayName` 是便于识别的名称。
2. 把顶层的 `activeProfile` 改为要使用的 `id`，即可选择对应配置。
3. 重新构建并安装应用，再启动应用。资源文件随安装包打包，不会从电脑实时读取；已有 App 内保存的配置时优先使用运行时配置。

下面展示如何替换顶层的 `activeProfile` 与 `profiles`；其余顶层字段保留。这里的地址和模型名都是虚构占位符，不能调用真实 API：

```json
{
  "activeProfile": "example-b",
  "profiles": [
    {
      "id": "example-a", "displayName": "测试配置 A",
      "provider": "example-provider", "protocol": "openai-chat-completions",
      "baseUrl": "https://example.com/v1", "model": "example-model-a",
      "credentialId": "example-credential", "supportsAudioInput": false,
      "supportsToolCalling": false
    },
    {
      "id": "example-b", "displayName": "测试配置 B",
      "provider": "example-provider", "protocol": "openai-chat-completions",
      "baseUrl": "https://example.com/v2", "model": "example-model-b",
      "credentialId": "example-credential", "supportsAudioInput": false,
      "supportsToolCalling": false
    }
  ]
}
```

此示例选择 B；把 `activeProfile` 改成 `example-a` 就选择 A。实际音频和工具能力应根据你选用模型的官方说明填写。

| 字段 | 如何填写 |
| --- | --- |
| `schemaVersion` | 保持 `1`，表示当前配置格式版本 |
| `activeProfile` | 当前选择的配置 `id`，默认 `custom` |
| `connectTimeoutMs` / `readTimeoutMs` | 连接 / 读取超时，单位毫秒；必须是 1000～300000 的整数，已用于真实请求 |
| `id` / `displayName` | 配置编号 / 显示名称，不能为空；编号去除首尾空格后不能重复 |
| `provider` | 自行填写供应商标识，不预设厂家 |
| `protocol` | 真实请求目前支持 `openai-chat-completions`；其他标识可以保存，但请求层会明确拒绝 |
| `baseUrl` | HTTPS 基础地址，末尾斜杠会自动去掉；使用域名或 IPv4 地址，可带端口；不能包含用户名、密码、查询参数或片段。Chat Completions 的基础地址不要带 `/chat/completions` |
| `model` | 供应商提供的模型名称 |
| `credentialId` | 查找运行时密钥的编号，例如 `my-test-key`，不是 API Key 本身；切换编号后需设置对应密钥 |
| `supportsAudioInput` | 模型是否支持音频输入，填 `true` 或 `false`；不会开启录音或自动转写 |
| `supportsToolCalling` | 模型是否支持工具调用，填 `true` 或 `false`；不会自动执行应用功能 |
| `enableThinking`（可选） | 布尔值，仅用于支持 `enable_thinking` 扩展的服务；未填写则不发送此参数，普通兼容接口应省略 |

默认空白模板的五项连接资料（`provider`、`protocol`、`baseUrl`、`model`、`credentialId`）可逐步填写。当前选中的配置缺少其中任一项时，状态为 `unconfigured`；未选中的配置可以保持空白。所有配置仍须满足字段类型与地址格式要求。

### 当前能验证什么

启动日志会出现 `AI config status: ...`：`configured` 表示资料已完整填写；`unconfigured` 表示未填完整；`invalid` 表示 JSON、字段、地址或编号有误；`read-error` 表示资源读取失败。加载过程中服务状态为 `loading`。日志不打印配置内容，配置出错也不阻塞现有页面。

现已提供 OpenAI Chat Completions 文本请求适配器和应用内密钥设置。`configured` 仍只表示连接资料完整；真实可用性需发送问题验证。语音转写使用单独配置，不由此处的聊天配置开启。Anthropic Messages、环境变量读取尚未实现。**不要把 API Key 填进配置文件或提交到 Git。**

维护位置：`models/AIConfigModels.ets` 定义字段；`services/AIConfigParser.ets` 校验内容；`services/AIConfigService.ets` 加载和切换活动配置；`services/AIConfigRuntimeStore.ets` 写入手机私有 JSON 文件；`services/AIConnectionService.ets` 检索模型并保存选择；`services/AIConfigResourceReader.ets` 读取安装包中的 UTF-8 文件；`services/AIStartupService.ets` 在首页建立后异步初始化配置与私有密钥存储，`entryability/EntryAbility.ets` 提供存储上下文。这些路径均相对于 `entry/src/main/ets/`。

开发验证：使用 Node.js 24.14.1（本机 DevEco Studio 自带版本）执行 `node --test scripts/test-ai-config.mjs`。测试直接运行去除类型后的纯 ArkTS 解析和状态服务，覆盖模板、切换、错误输入、重复初始化与返回副本；平台资源读取及 ArkTS 兼容性还需通过下文 HAP / APK 构建验证。

### 真实文本问答的配置与体验

1. 填写通用配置文件。个人测试可复制为同目录的 `ai-config.local.json`；debug 构建优先读取该文件，文件已加入 Git 忽略。它只能包含地址、模型与凭证编号等连接资料，不能包含密钥。release 构建使用通用配置；个人配置文件仍是资源文件，分享或发布产物前应移出 rawfile 目录。
2. 使用平台模型列表中的准确模型名。当前本机个人资源配置与共享模板均已清空连接资料，新生成的安装包不预设 API 地址、模型或凭证编号。推荐安装后在 App 的连接设置中选择模型；不要把个人测试资源带进要分享的安装包。
3. 按下文构建安装，打开 **右上角设置 → AI 连接设置**，确认地址、粘贴 API Key，获取模型列表并点击所需模型保存。已有私有密钥会在密码框中隐藏显示，可直接获取列表或替换。关闭设置后清空页面的密钥草稿。密钥按 `credentialId` 写入应用私有 Preferences；重启后可继续使用，卸载或清除应用数据后需重新填写。不是硬件加密保管，生产应用应通过自己的服务端保管平台密钥；Android 禁用普通应用备份。
4. 发送“什么是数据库主键？”，再追问“给个例子”。输入内容、最近最多六轮成功问答及有限的示例课表/当前作业资料会发给所配置服务。当前一次性显示完整文本回复，不是流式输出；最大输出 1024 token。
5. 点击新对话取消进行中的请求并创建会话；旧消息仍可从历史回看。切页、重启和恢复示例作业不删除历史。请求中断的消息标注“未完成”，不自动重发；失败消息不加入后续模型上下文。模型没有修改作业或课表的工具，麦克风仍只演示状态。

连接资料不完整时继续原型模式；资料格式错误或协议不支持时明确提示。已填写资料但未设置密钥时会打开连接设置。认证失败、权限不足、限流/额度不足、超时及响应格式错误会显示安全提示，不显示服务端错误原文，也不自动重试或伪造本地回复。

运行 `node --test scripts/test-ai-config.mjs scripts/test-ai-chat.mjs scripts/test-ai-connection.mjs scripts/test-ai-runtime-store.mjs` 验证配置、文本问答、模型检索和运行时文件保存。`OpenAIChatService.ets` 构造请求并解析响应，`AIConversation.ets` 保存有限历史并隔离过期结果，`AIHttpTransport.ets` 调用平台网络接口，`AICredentialStore.ets` 管理运行时私有凭证。请求格式参考 [官方兼容接口说明](https://help.aliyun.com/zh/model-studio/qwen-api-via-openai-chat-completions/)；实际地址以用户配置为准。

## 项目目标

- 接入至少一种云端大模型，支持多轮文本对话。
- 实现能够推进任务或调用工具的 AI Agent，而不是单轮聊天外壳。
- HarmonyOS 支持 ASR → Agent → TTS 语音链路。
- 三端支持会话历史本地持久化与回看。
- 使用 ArkUI-X 维护共享业务代码并交付 HAP、APK 和 iOS 产物。

## 环境要求

- Windows 11 x64。
- ArkUI-X SDK 26.0.0.28。
- DevEco Studio 26.0.0.821 与 HarmonyOS SDK 26.0.0。
- Android Studio、Android SDK 36.0.0、Android Platform 33。
- Node.js、ohpm、Hvigor 和 JDK 版本见 [toolchain-versions.md](toolchain-versions.md)。
- iOS 构建需要 macOS、Xcode 和有效的 Apple Developer 签名环境。

## 初始化

```powershell
git clone https://github.com/James-J-Z/StudyHelper.git
cd StudyHelper

ace check -v
ohpm install
```

上述命令要求 ACE、ohpm 已加入本机 `PATH`。若 `ace` 无法识别，可在当前 PowerShell 会话中使用完整工具路径：

```powershell
$ace = "$env:LOCALAPPDATA\ArkUI-X\Sdk\26.0.0\arkui-x\toolchains\bin\ace.cmd"
& $ace check -v
```

若 `ohpm` 无法识别，使用自己的 DevEco Studio 安装目录下的 `tools\ohpm\bin\ohpm.bat` 执行 `install`，或将该 `bin` 目录加入 `PATH`。SDK 或 IDE 安装在其他位置时，不要照抄其他成员的绝对路径。

如果 `ace check -v` 找不到 SDK，请先通过 `ace config` 配置 ArkUI-X、HarmonyOS SDK、Android SDK、DevEco Studio 和 Android Studio 的本机路径。

可以用 `& $ace config -h` 查看本机版本支持的配置参数。常用参数为 `--arkui-x-sdk`、`--harmonyos-sdk`、`--android-sdk`、`--deveco-studio-path`、`--android-studio-path`；设置后再次执行环境检查。即使只构建 Android APK，ACE 也需要 HarmonyOS 编译环境来生成共享 ArkTS 产物，不能只安装 Android SDK。

首次克隆后，先完成 SDK 检查和 `ohpm install`，再按所选平台构建；仓库不会携带每个人的 `local.properties`、Android Debug keystore、鸿蒙证书或 ACE 生成的运行库。

## HarmonyOS 构建与运行

1. 使用 DevEco Studio 打开项目，在 `File > Project Structure > Signing Configs` 中为自己的开发者账号配置自动 Debug 签名。
2. 不要提交包含本机证书路径和加密口令的 `build-profile.json5` 修改。
3. 执行构建：

```powershell
ace build hap --debug
```

签名配置正确时，产物位于：

```text
entry/build/default/outputs/default/entry-default-signed.hap
```

可通过 DevEco Studio 运行，或连接设备后执行：

```powershell
hdc install -r entry/build/default/outputs/default/entry-default-signed.hap
hdc shell "aa start -a EntryAbility -b com.hdukk.studyhelper"
```

如果设备中仍安装着旧的 unsigned 包，需要先卸载旧包；卸载会清除该应用的本地数据。

Debug Profile/证书可能有有效期和设备授权限制，团队成员必须使用自己的签名配置；证书到期或增加真机时，在 DevEco Studio 中重新配置或签发后复验。Android 的 Debug 签名由本机工具链生成，两端 Debug 产物都不能当作正式 Release 发布包。

### 鸿蒙模拟器已启动，但 DevEco Run 失败

先查看 **Build** 输出。2026-10-09 本机在 `CompileArkTS` 阶段反复出现 `Cannot find module '@ohos/hvigor'`，调用栈位于 `worker-action.js`，随后 IDE 显示 `Launch failed`。SDK 内的 Hvigor 文件存在，但并行编译工作线程无法按模块名找到它；重启后台进程曾暂时恢复，后续仍复发。

项目已在根目录 `hvigorfile.ts` 注册 `hvigor/worker-modules.ts` 构建插件。每次构建，它为当前选中的 Hvigor 在 `.hvigor/worker-node-modules` 建立目录链接，并通过 `NODE_PATH` 提供给新编译线程。链接随项目缓存自动生成，不修改 DevEco 安装目录，不固定本机 SDK 路径，也不另装一份编译器。保持并行构建开启即可；DevEco 的 `--parallel` 参数会覆盖配置文件中的 `parallel: false`。

项目同时在 `hvigor/hvigor-config.json5` 固定 `nodeOptions.maxSemiSpaceSize: 32`。当前工具链原默认参数为 16；启动参数变化时，Hvigor 会自动替换不兼容的旧 daemon，让模块修复对新线程生效。因此更新到包含这项配置的版本后，直接同步项目并 Run 即可，无需先手动停止后台进程。后续构建参数不变，继续复用新 daemon；清理生成的模块链接后也会自动重新生成。

`maxSemiSpaceSize` 是 V8 半空间大小（MiB），并非整个编译进程的内存上限。不要反复改这个值来强制重启。本机已按 IDE 的参数验证自动迁移和连续完整编译；工具链升级后需要重新验证。若仍有同类错误，保留第一条错误和启动日志，检查最新构建配置是否已经生效；`--stop-daemon` 仍可用于故障诊断。详见 [自动迁移验证记录](docs/docs_old/superpowers/2026-10-10-hvigor-runtime-verification.md)。

命令行构建还需正确设置 `DEVECO_SDK_HOME` 为 DevEco 的 SDK 根目录。不要仅因手机模拟器已打开，就认定新版应用已安装。鸿蒙和 Android 的私有密钥各自保存，首次在鸿蒙运行需在“右上角设置 → AI 连接设置”保存一次密钥。

## Android 构建与运行

在 Windows 上，用 Android Studio 打开 `.arkui-x/android`，等待 Gradle 同步，然后选择 **Build → Build Bundle(s) / APK(s) → Build APK(s)**。无需先手工清缓存或准备语音库。Run 用于连接设备调试；分享安装包请使用 Build APKs，避免 IDE 调试安装的 testOnly 限制。

也可以在项目根目录执行同一条构建流程，ARM64 安卓手机用：

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\build-android-debug.ps1 -TargetPlatform arm64
```

电脑上的 x86_64 模拟器用：

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\build-android-debug.ps1 -TargetPlatform x86_64
```

两个入口均调用 Gradle 的同一条任务链：ACE 编译共享 ArkTS → 按完整源码及已安装 SDK 的 API/Kit 映射补齐各架构原生库与依赖 → 自动准备缺失的语音运行库 → 检查资源及原生库 → 生成 APK。不会再只根据增量编译中本次变动文件的接口清单复制原生库。首次缺少语音运行库缓存时需要联网下载固定版本并校验 SHA-256；已有缓存不重复下载。模型权重仍不打入 APK。

Android Studio Build APKs 默认生成三架构包；Run 按所选设备架构构建。独立脚本按 `-TargetPlatform` 生成单架构包，不改写仓库中的 `abiFilters`，不再无条件执行 ACE Clean。脚本还检查最终 APK 内的 ArkTS 资源、网络、Preferences、文件校验、数据库和语音库是否完整；缺失仍会报错，不通过删除检查来掩盖问题。

2026-12-06 验证：人为移走一份语音运行库缓存后，普通 Gradle 三架构构建自动恢复并成功；独立 ARM64 脚本在未设置 `JAVA_HOME` / `ANDROID_HOME` 的测试进程中自动使用本机已安装工具构建成功；随后不执行 Clean，切回三架构再次成功。最终 APK 检查三种 ELF 架构、关键依赖、ArkTS 资源及无 `testOnly` 标记通过，804 项脚本检查全部通过。未安装设备，也未修改 SDK。日志保存在 Git 忽略的 `.local/android-build-20261206/`。

ACE 安装在其他位置时，完整脚本传入 `-AcePath '自己的 ace.cmd 路径'`；Android Studio / Gradle 可通过 `-ParkuiXAcePath=自己的路径` 指定工具，或在本机用户级 `gradle.properties` 设置 `arkuiXAcePath`。默认 Windows 路径为 `%LOCALAPPDATA%/ArkUI-X/Sdk/26.0.0/arkui-x/toolchains/bin/ace.cmd`，其他系统使用 `PATH` 中的 `ace`。HarmonyOS 编译环境仍须按初始化章节配置：Gradle 优先使用 `DEVECO_SDK_HOME`，未设置时读取项目根目录本机 `local.properties` 的 `hwsdk.dir`。这些个人路径不提交 Git。

本机 ACE 26.0.0.28 的 `build bundle` 在额外导出 `.arkui-x/build/ace_assets` 时可能打印 `ReferenceError: newContinue is not defined`；Android 目录的资源和原生库在此前已准备完成。当前 Gradle 仍会严格检查实际 Android 输入，不以这条命令的成功提示代替资源校验；未修改 SDK 安装文件。若校验失败，使用完整构建脚本并保留日志。

独立脚本默认能使用 Windows 常见 Android SDK 安装位置及项目本机 `local.properties` 指向的 DevEco JBR。自定义环境继续通过 `ANDROID_HOME`、`JAVA_HOME` 或 Android Studio 的 SDK/JDK 设置指定。SDK、JDK 本身仍需安装，项目不会擅自升级它们。

APK 输出位置：

```text
.arkui-x/android/app/build/outputs/apk/debug/app-debug.apk
```

连接 Android 设备或启动模拟器后执行：

```powershell
$adb = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"
& $adb devices -l
& $adb -s emulator-5554 install -r .arkui-x/android/app/build/outputs/apk/debug/app-debug.apk
& $adb -s emulator-5554 shell am start -W -n com.hdukk.studyhelper/.EntryEntryAbilityActivity
```

`emulator-5554` 是示例序列号，应替换为 `devices -l` 中自己的设备；多设备同时在线时务必明确指定目标。若状态为 `offline` 或还在启动，等待设备进入 Android 桌面、ADB 状态为 `device` 后再运行。

以上 `x86_64` 命令面向当前 Android 模拟器。使用 ARM64 安卓手机时，以前述 `-TargetPlatform arm64` 脚本构建匹配产物，再指定该手机的 ADB 序列号安装。不要把构建和包内容检查通过等同于已经验证真机。

需要使用 Android Studio Run 时：

1. 用 Android Studio 打开 `.arkui-x/android` 子目录，而不是项目根目录。
2. 将 Gradle JDK 设为 JDK 17；仓库中的 `gradle-daemon-jvm.properties` 也会约束 Gradle Daemon 使用 Java 17。
3. 执行 `Sync Project with Gradle Files`。
4. 在顶部运行配置下拉框选择仓库提供的 `StudyHelper Android`（类型为 `Android App`），Module 应为 `app`（IDE 内部名称为 `StudyHelper.app`），Launch 为 `Default Activity`。
5. 选择模拟器并运行；先确认 Build 中的 `prepareArkUiXDebug` 与 `verifyArkUiXDebug` 成功，再查看应用页面。

### Android Studio 提示 `Error: Module not specified`

这个错误表示当前选中的运行配置没有绑定应用模块，不表示 `app` 模块或 ArkTS 页面丢失。即使项目中已有正确的 `app` 配置，选中另一个 Module 为空的配置仍会报错。

共享运行配置位于 `.arkui-x/android/.run/StudyHelper Android.run.xml`，绑定 `StudyHelper.app`，运行前执行 Android Gradle 构建（包含 ArkTS 资源准备与校验），随后安装 APK 并启动默认 Activity。

若修复时 Android Studio 已经打开项目，请先关闭该项目，再重新打开 `.arkui-x/android`，等待 Gradle 同步完成，在顶部下拉框选择 `StudyHelper Android` 后运行。如果仍使用自建配置，请进入 `Run > Edit Configurations`，选中该配置并将 Module 改为 `app`，不要选择 `:app:testDebugUnitTest` 测试配置。运行配置的用法见 [Android 官方文档](https://developer.android.com/studio/run/rundebugconfig)。

`.idea/workspace.xml` 属于本机 IDE 状态，继续保持 Git 忽略；共享的 `.run/StudyHelper Android.run.xml` 可以随项目提交，不含本机路径、设备序列号或签名信息。

`.arkui-x/android/app/libs`、`.arkui-x/android/app/src/main/assets/arkui-x` 和 `buildArkTS*` 均为 ACE 生成物，不提交到 Git。

### Android 白屏 / 黑屏：区分资源缺失与图形显示问题

2026-10-11 现场白屏的 APK **没有任何 `assets/` 文件**。日志报 `bundleInfo_ is nullptr`、`runtime_ is nullptr`，界面只有 6 个系统节点，没有项目页面。这是模块和页面资源未打包，不是模型 Key 或云端服务错误。

DevEco / Hvigor 的 Clean 会删除生成的 Android assets；以前 Android Studio 只执行 Gradle，仍能成功打出不含 ArkTS 页面的空壳 APK。现在 Gradle 自动重新准备这些资源，并在打包前验证资源与三种 ABI 的关键原生组件；缺失时中止构建，不安装白屏包。x86_64 模拟器也不再依赖 ARM 转译。

本轮验证包括缺资源时的失败保护、普通 Gradle 自动恢复构建、完整 ACE APK 构建、三次应用进程冷启动和模拟器完整冷启动；同时检查真实截图。详细证据见 [Android 启动修复记录](docs/docs_old/android-startup-verification-2026-10-11.md)。启动回归脚本只停止并重启本应用，不卸载、不清除应用数据、不请求模型：

```powershell
./scripts/android-startup-smoke.ps1 -Serial emulator-5554 -Cycles 3
```

它验证页面节点并保存截图到 `%TEMP%/StudyHelper-startup-smoke`；仍需人工查看截图。模拟器的完整冷启动另用 Device Manager 的 `Cold Boot`，不使用 `Wipe Data`。旧 Quick Boot 快照若保留旧进程状态，更新后先完整冷启动一次。[快照与冷启动说明](https://developer.android.com/studio/run/emulator-snapshots)

以下是另一次历史黑屏现象，不能与这次空资源白屏混为一谈：

2026-10-08 在 Android Studio Run 后复现过黑屏：日志显示 `LoadPage Success`，无障碍层能读取 52 个原型界面节点，但屏幕仍为黑色，并伴有 Vulkan 渲染上下文和 Surface 相关错误。因此这次现场不是“没有指定 Module”或“没有加载页面”，应优先排查图形显示链路。

- 历史 APK 只有 ARM 原生库，系统通过 ARM 转译运行；2026-10-11 已补齐并验证原生 x86_64 引擎。仍应同时检查 ACE 目标架构、`app/libs` 和最终 APK，不只看命令参数。
- 不宣称解决所有 GPU / Vulkan / Quick Boot 兼容问题。若日志已有 `LoadPage Success` 且节点存在，但截图黑屏，继续排查图形后端；这与资源缺失的白屏属于不同故障。
- 先关闭模拟器，在 `Tools > Device Manager` 的该设备菜单选择 `Cold Boot` / `Cold Boot Now`，等待桌面稳定后再 Run。Cold Boot 完整启动系统；Quick Boot 恢复上次保存的系统与应用状态，通常更快。[快照与冷启动官方说明](https://developer.android.com/studio/run/emulator-snapshots)
- Cold Boot 不会卸载应用或清除本地数据；不要把它与 `Wipe Data` 混淆。若冷启动仍黑屏，继续检查 ABI 和图形后端，保留日志，不要直接删模拟器或清除数据。

Vulkan 与快照的限制可参考 [Android Emulator 官方故障说明](https://developer.android.com/studio/run/emulator-troubleshooting#unable-create)。之前的构建及 UI 验证记录证明当时流程可运行，不代表模拟器反复关闭/恢复或所有显卡环境已经验证稳定。

### 开发、运行与调试的日常顺序

1. 修改 `entry/src/main/ets` 中的共享代码或 `entry/src/main/resources` 中的资源。
2. 鸿蒙端从项目根目录执行 ACE 构建或使用 DevEco。Android Studio Run 已自动调用资源准备；遇到原生组件校验失败时，从根目录运行完整 Android 构建脚本。
3. Android 端选择 `StudyHelper Android` 和正确设备再 Run；鸿蒙端使用 DevEco Studio 和自己的 Debug 签名运行。
4. 检查页面、交互及日志；Android 原型回归脚本通过后，仍要查看截图。切换构建平台或目标 ABI 后，重新核对 Android 的生成库和最终 APK，不能只复用另一轮产物。
5. Android Studio 可用于查看 Logcat 和调试 Android Java 宿主；共享 `.ets` 不会因此变成 Java 源码，业务代码仍在 DevEco Studio / ArkTS 工程中维护。

仅做日志诊断时可从项目根目录执行：

```powershell
$adb = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"
& $adb -s emulator-5554 logcat -d -s Ace JSApp ArkCompiler StageActivity
```

## iOS

工程最低支持 iOS 15，构建需使用带 iOS 17 SDK 的 Xcode 15 或更高版本。应用和课表扩展使用相同的版本号和 App Group。

- iOS 15、16 可以分别添加本周和下周课表。iOS 17 起支持切周、刷新和大号组件分页。小、中尺寸显示当天摘要，大号显示周课表，每页最多 10 节，跨页课程会在两页分别显示对应部分。
- 已有的本周、下周组件仍按种类共享周次。若需独立操作，在 iOS 17 或更高版本添加“课间学伴·独立课表”，长按编辑，为各张组件设置不同的正整数编号。相同编号共享周次和页码。
- 刷新按钮重新读取共享快照。主应用启动、从后台返回及课表变更时会重新发布。超过 24 小时未同步时，点课表打开应用以读取数据库。整学期快照超过 4 MiB 时，改为保留近期周次。超出覆盖范围会提示重新同步。
- 左侧边缘返回会先尝试收起停靠键盘，再按页面层级处理弹窗、录音和子页面。主页面无可关闭内容时不触发退出。拒绝相机或麦克风权限后，可主动选择“打开设置”。

### Windows 资源准备

在仓库根目录执行以下命令。按本机安装位置修改 DevEco Studio 和 ArkUI-X SDK 路径。

```powershell
node scripts/prepare-ios-assets.mjs "E:/DevEco Studio" "$env:LOCALAPPDATA/ArkUI-X/Sdk/26.0.0/arkui-x"
py scripts/prepare-ios-speech-runtime.py
py scripts/check-ios-readiness.py
```

第一条命令编译共享 ArkTS 并替换 `.arkui-x/ios/arkui-x` 下的生成资源，排除源码映射、测试模块和本机调试凭据。第二条命令校验并解包 sherpa-onnx v1.12.17 的预编译 iOS 库，检查真机和模拟器架构。模型仍在应用内按需下载。两个输出目录均由 Git 忽略。不要把自动生成且带有本机绝对路径的 `buildArkTS.sh` 复制到其他电脑执行。

第三条命令只读检查启动图、权限、App Group、共享资源和原生依赖。若当前机器已有 Android 调试 APK 与鸿蒙未签名 HAP，追加 `--packages` 比较包内主模块。ACE 构建安卓可能重新复制测试资源到 iOS 目录，此时再次执行第一条命令后再检查。Windows 下标为 MAC 的项目是待办项。使用 `--device` 时，未就绪的 Xcode、开发团队和 iOS 主框架会使检查失败。静态检查无法确认签名证书、描述文件或真机行为。

### macOS 构建与验收

1. 在 Mac 配置 DevEco Studio、ArkUI-X SDK、ACE 和 Xcode，使用本机路径生成 `local.properties`。从 Git 检出后执行 `python3 scripts/prepare-ios-speech-runtime.py`。如需从源码编译语音库，可使用 `bash scripts/prepare-ios-speech-runtime.sh`。
2. 执行 `ace build ios --debug --simulator --nosign`，检查 ACE 生成的 iOS 资源、`libarkui_ios.xcframework` 和各原生插件。Windows 的共享资源检查不能替代这一步。
3. 打开 `.arkui-x/ios/app.xcodeproj`，为 app 和 ScheduleWidget 选择同一开发团队，确认两者都启用了 `group.com.hdukk.studyhelper`。如果换用自己的标识，同步更新两个 Bundle ID 和两个目标的 App Group。签名后在真机安装。
4. 验证冷启动和重启后的会话、任务、错题及课表，检查学习通登录与 Cookie、教务导入、PDF 预览、HEIC 附件、麦克风授权及录音中断。网络测试优先使用 HTTPS，局域网访问需用户授权，未全局放开明文 HTTP。
5. 在刘海屏和 iPad 上检查输入框、浮动键盘、横竖屏和左侧边缘返回。验证组件切周、刷新、跨日显示及点击后冷启动和热启动跳转。

## 相关文档

- [工具链版本基线](toolchain-versions.md)
- [跨端构建与签名 Spike 报告](spike-report.md)

两份文档中的版本、产物摘要与证书日期对应各自注明的核验日期，不是每次构建后自动更新的实时数据；本 README 的原型验证和已知问题是后续补充记录。

## 三人协作建议与下一步

- A/B/C 不绑定固定目录；按功能分支认领任务，并提前约定数据类型、状态归属和服务接口。公共类型、主入口和共享组件发生并行修改时，应先沟通，避免三人重复维护状态。
- 从最新 `main` 创建功能分支，提交具体改动文件，再推送分支并通过 Pull Request 合并。合并前检查构建结果、页面截图和 README 是否与实际行为一致；不要提交本机签名变化或批量升级 IDE/Gradle 版本。
- 下一轮继续扩测 Android 真机、GPU 与快照恢复兼容性，在已完成的会话/作业本地存储与云端问答基础上接入真实工具和鸿蒙 ASR/TTS。每接入一项真实能力，都替换对应模拟逻辑并补充失败/取消场景验证。
- iOS 需补充模拟器和真机验证。正式验收前仍需按课程要求补齐三端文本对话、会话回看、构建安装说明、架构图和演示材料。

## 提交安全

提交前至少执行一次：

```powershell
git status
git diff --cached
```

禁止提交 `local.properties`、签名证书、密钥库、Provisioning Profile、API Key、模型密钥或其他账号凭据。


## iOS build snapshot

This repository contains the current StudyHelper code snapshot from https://github.com/James-J-Z/StudyHelper, source revision `8e412ca27ce73013ebb92ceac109f9fff006185c` on `codex/local-narration-download`. Original source attribution is retained. The iOS workflow runs on this repository; the original repository is unchanged.

The snapshot includes iOS local narration download reliability improvements, the continuous voice capture adapter, and the TTS-enabled sherpa-onnx v1.12.17 runtime preparation fix. Unsigned IPA artifacts require local signing before installation. No personal configuration, signing credentials, or device backups are included.
