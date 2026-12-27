# 错题本 Implementation Plan

> **For agentic workers:** Use superpowers:executing-plans; each task uses failing tests, minimal implementation, and verification.

**Goal:** 在现有应用内实现错题夹、原图录入、自行作答批改和间隔回顾，最后尝试学习通读取。

**Architecture:** SQLite Store 与现有数据库共享事务队列；答题状态和复习算法不引用 ArkUI；平台图片桥负责图片持久保存。Screen 只排版与事件转发，可替换 UI。

**Tech Stack:** ArkTS / ArkUI-X、SQLite、Android Java bridge、HarmonyOS 系统图片/拍照接口、Node SQLite tests。

**Spec:** ../specs/2026-11-27-wrong-question-notebook-design.md

## Global Constraints

- Android / HarmonyOS；iOS 暂缓；沿用现有工程位置和工具链。
- 不做 AI 识图/拆题/自动采集聊天；保存原图、手填标题答案备注。
- 学习通夹仅实际导入时创建；编号与名称分离，回收编号。
- 删除先确认，清空包括学习通夹；五个主页面两秒返回退后台。
- 不提交或推送；在本地 feature 分支实施，不移动用户的项目目录。

## Review Focus

- 编号回收后旧图片与旧远端身份不可关联到新夹：存储测试覆盖。
- 异步图片选择取消/保存失败不留下错题或删除相册原件：图片管理测试覆盖。
- 一次提交重复批改不能增长复习间隔：答题服务测试覆盖。
- 折叠备注不能改变答案提醒许可：答题状态测试覆盖。
- 根层返回与子页面返回/弹窗优先级：导航逻辑测试与设备手测覆盖。

### Task 1: 数据、存储与复习规则

Files: models/WrongQuestionModels.ets; services/WrongQuestionStore.ets, WrongQuestionReview.ets, WrongQuestionStudyService.ets; StudyRepository.ets; scripts/test-wrong-questions.mjs。

Interfaces: WrongQuestionStore 提供 initializeSchema(由主仓库迁移)、listFolders/createFolder/renameFolder/deleteFolder/clearFolders、listQuestions/createQuestion/readQuestion、submitAnswer/gradeAnswer、saveSort、listCleanup/ackCleanup。复用 StudyDatabaseAccess；整数夹 ID、独立题目 ID。

- [x] 先写并运行失败测试：回收栈与重启、迁移与回滚、三类内容非空、排序空值、删除范围、答题批改与 SM-2。
- [x] 实现模型、Store 和纯函数/答题状态；旧库版本 5 增量迁移到 6。
- [x] 运行新增测试与原存储/课表/学习通测试。

### Task 2: 两端图片与应用退后台

Files: services/WrongQuestionImages*.{ets,js,d.ts}; Android WrongQuestionBridge.java、Activity、Manifest/provider paths；Harmony 动态加载图片模块；services/RootBackService.ets。

Interfaces: pickImage(context,android,camera): Promise<managed-image|null>; deleteManagedImage(path); sendAppToBackground；RootBackService.press(now) 返回 prompt/background。

- [x] 先写失败测试：保留原图字节、路径边界与清理重试、两秒阈值与重置。
- [x] 使用系统相册/相机，复制到私有目录；Android FileProvider 授权相机保存原图。
- [x] 验证逻辑测试和平台编译；设备操作由用户执行。

### Task 3: 页面与业务控制器

Files: application/WrongQuestionNotebookController.ets；screens/WrongQuestionsScreen.ets；components/WrongQuestion*.ets；Index.ets、BottomNavigation.ets、新图标。

Interfaces: Controller 管理 route(folder/detail/create/root)、数据加载、录入与答题状态、排序与回顾队列；UI 用回调获取快照；back() 只返回父页面。Index 转发设备返回及根层退后台。

- [x] 写并运行控制器失败测试：页面替换、展开许可、返回层级、持久排序、一次批改。
- [x] 实现五入口、根夹卡片、夹内双底栏、详情输入半屏、确认弹窗与标题/时间展示。
- [x] 将图片操作、答题状态及存储接入控制器；验证相关测试。

### Task 4: AI 预留与学习通最后尝试

Files: services/AIWrongQuestionService.ets、ChaoxingWrongQuestionService.ets；学习通读取界面/集成；匿名 HTML fixtures；docs/wrong-question-notebook-api.md。

Interfaces: saveAIWrongQuestion(store,folderId,input) 返回已存数据；学习通纯提取器读取明确判错内容，sourceKey 去重，成功后才建夹。

- [x] AI 接口使用实际存储测试；提供调用、参数、结果、错误、例子文档。
- [x] 基础功能完成后分析现有登录 Web 页面与已批改详情；用匿名真实结构样例验证逐题提取与错误识别。
- [x] 尝试复用当前学习通会话；无法真实站点验证时明确记录，禁止将匿名样例通过描述为真实读取成功。

### Task 5: 全量验证与交付

- [x] 全部 Node 测试；失败按名称如实报告，检查是否本次造成。
- [x] HarmonyOS 完整 assembleHap、Android 完整 assembleDebug；检查包内资源及库。
- [x] 独立代码审查；重要问题补失败测试后修复。
- [x] 更新 README/文档索引、验收记录、手测步骤与包路径；不控制设备、不安装、不提交推送。

设备交互及真实学习通登录仍待人工验收，详见交付记录；本计划的实现/桌面检查完成不代表这些实测已通过。
