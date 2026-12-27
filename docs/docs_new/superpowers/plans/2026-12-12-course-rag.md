# 课程知识库与学伴 RAG 执行计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development to implement this plan task-by-task.

**Goal:** 增量提供课程资料管理、三种学伴模式的本地检索和可信引用，并允许结合现有错题学习。
**Architecture:** 独立 KnowledgeStore 在本机数据库管理版本、正文和检索，平台文件/PDF 适配层管理原件。UI 使用设置入口、课程列表和资料子页；Agent 通过受控工具取得片段，引用快照随消息保存。
**Tech Stack:** ArkTS/ArkUI-X，SQLite/RDB，现有 LangGraph.js、AgentModelBridge，随包 PDF.js（两端验证后交付）。
**Spec:** `../specs/2026-12-12-course-rag-design.md`、`../specs/2026-12-12-course-rag-ui-design.md`。

## Global Constraints

- Android/HarmonyOS；iOS 暂缓；无独立服务，不改变现有 API 连接。
- 沿用现有视觉风格，只增量接入；不删除或重置既有数据、功能和内容，不改学习通采集流程。
- 文件先成功处理再发布；取消、替换失败不破坏已有可用资料；旧引用保留摘录。
- 不把 API 附件上传当作本机知识库入库；不自动上传整份文档；不假装已读图片题。
- 不推送远程，不控制或安装到用户设备；每阶段报告具体人工验收项。

## Review Focus

1. PDF 中文、公式附近、跨页表格提取异常不能显示假成功。
2. 中文同义/英文缩写、跨课程重名与无答案问题不能硬匹配。
3. 取消或切换会话后的迟到结果不能落到新会话。
4. 替换/删除资料后历史引用必须显示旧摘录，不能指向新正文。
5. 考前练习不通过引用提前泄题，错题原错答不充当权威资料。

## Task 1：资料存储与检索

**Files:** 新增 `models/KnowledgeModels.ets`、`services/KnowledgeStore.ets`、`services/KnowledgeSearch.ets`；测试 `scripts/test-course-knowledge.mjs`。
**Interfaces:** `KnowledgeStore(database: StudyDatabase)`，`initialize():Promise<void>`，`listCourses():Promise<KnowledgeCourse[]>`，`listDocuments(courseId?:string):Promise<KnowledgeDocument[]>`，`getDocument(id:string, revision?:string):Promise<KnowledgeDocument|undefined>`，`importDocument(input:KnowledgeImportInput,cancelled?:()=>boolean):Promise<KnowledgeDocument>`，`removeDocument(id:string):Promise<void>`，`setEnabled(id:string,enabled:boolean):Promise<void>`，`search(query:string,courseId?:string,limit?:number):Promise<KnowledgeHit[]>`。

模型包含课程 id/name，文档 id/revision/title/format/source/enabled/text/pages/filePath，片段及来源位置。ImportInput 包含 courseId/courseName/title/format/source/text/pages?/filePath?/replaceId?；PDF pages 为 `{page:number,text:string}[]`。生成版本由存储负责。内部维护独立表，不修改现有 StudyRepository 初始化或 user_version。

- [x] 先写实际 SQLite 测试，确认导入、课程隔离、版本替换回滚、取消、停用/删除及查询结果，运行并观察失败。
- [x] 实现结构化分段和中文/英文轻量检索，保持浏览器/Node 可测，不依赖原生全文扩展。
- [x] 测试同义词、英文缩写、弱相关无结果、不同课程同名、重复内容与历史 revision 读取；记录实际耗时。
- [x] 任务审阅，修复具体问题，保留已有业务数据库及其测试。

## Task 2：本机导入、PDF 与课程 UI

**Files:** 新增 `services/NativeKnowledgeLibrary.ets`、`services/NativeKnowledgeFiles.js/.d.ts`、平台选择桥、PDF 原文/解析组件及必要 rawfile 依赖、`screens/KnowledgeLibraryScreen.ets`；只在 `screens/SettingsScreen.ets`、`pages/Index.ets` 追加入口/路由。Android 桥只增加独立方法，不改变附件选择行为。
**Interfaces:** 导出 `getKnowledgeStore():KnowledgeStore|undefined`，`initializeKnowledgeLibrary(context):Promise<KnowledgeStore>` 供学伴读取；UI 接收课程建议 `CourseSchedule` 并从 listCourses/listDocuments 读取数据。引用原文通过受控 KnowledgeCitation 快照打开，处理页复用原文组件，不改主导航。

- [x] 随包 PDF.js 离线提取文字和页码、显示原页，桌面真实引擎验证中文与失败场景，不依赖 CDN。
- [ ] Android/HarmonyOS 原生 Web 引擎和文件选择器人工验收；构建不能替代此项。
- [x] 为平台文件复制/UTF-8、限额与取消及纯管理控制器建立可执行测试，先失败后实现。
- [x] 实现课程列表 → 资料子页、搜索、导入/批量导入、选择/填写课程、状态、三点替换/删除/内置启停、返回、原文定位；文件处理状态不锁住其余设置。
- [x] 带一个明确标注的内置课程样例，不冒充老师课件；创建完整原文，确保内置更新不覆盖个人资料。
- [x] UI/依赖任务审阅；双端构建验证。

## Task 3：学伴检索与引用

**Files:** 新增 `agent/KnowledgeTools.ets`、`services/KnowledgeCitations.ets`，增量修改 `services/AIConversation.ets`、`components/MessageBubble.ets`、`screens/ChatScreen.ets` 及必要 Markdown 链接事件。查询错题复用现有工具/存储。测试 `scripts/test-course-rag.mjs`。
**Interfaces:** 使用 `getKnowledgeStore`，注册 `search_course_knowledge`；工具返回 `KnowledgeHit[]`，本轮引用映射收集实际命中。引用用序列化快照随消息保存，不向模型提供任意本机路径；原文 UI 由 Task 2 接收快照事件。

- [x] 先测试三种模式真实工具调用、禁止伪造来源、无结果、权限、取消与错题查询，观察失败。
- [x] 通过现有 LangGraph 及当前 API 接入，保留普通问答、进度修复、错题核对、附件、公式、网页来源及旧历史。
- [x] 实现仅已使用来源的可点击引用，快照随消息保存；历史删除/替换后定位旧摘录。考前新题不展示可能泄题引用，反馈时再显示依据。
- [x] 明确模型能力限制；需要前置检索时沿用相同检索与取消语义，不另建 API 链路。
- [x] 任务审阅和针对性回归。

## Task 4：整体验证与交付

- [x] 全部 `scripts/test-*.mjs` 878/878、`git diff --check`、HAP 构建；未同时运行全量测试和构建。
- [x] 原项目 Android APK 构建成功；完整运行库、PDF资源及文件桥已核对，testOnly 未设置。
- [x] 各模块独立审阅及局部复审，修复具体重要问题。
- [x] 修复最终审阅确认的上下文截断问题并完成独立局部复审（25/25）；不以审阅代替设备运行验收。
- [x] 记录每项实际通过/未测状态、资料和设备范围；无当前可用密钥时不得宣称真实 API 已验收，无用户课程资料时不得宣称真实课程召回达标。
- [x] 保存人工验收步骤；保留本地分支，不自动推送。
- [x] 原项目 APK/HAP 路径与人工验收步骤已保存至交付文档。
