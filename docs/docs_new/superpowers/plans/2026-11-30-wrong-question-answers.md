> 此为2026-11-30的历史实施记录；本次复原与验证以 [2026-12-01验收说明](../../2026-12-01-wrong-question-reapply.md) 为准。

# 错题回答持久化实施计划（第一阶段）

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [x]`) syntax for tracking.

**Goal:** 普通详情与回顾均能恢复未提交回答，查看最新提交，并共享答案查看许可。

**Architecture:** Store 通过主仓库事务保存每题草稿及来源原回答，最新提交从现有 attempts 读取；独立回答草稿服务串行保存，Controller 编排，页面只消费快照。

**Tech Stack:** ArkTS / ArkUI-X、现有 SQLite/RDB 端口、Node 内置测试。

**Spec:** `docs/superpowers/specs/2026-11-30-wrong-question-import-review-design.md`。

## Global Constraints

- Android、HarmonyOS；不另起服务，不实施本轮其余三个阶段，不操作设备。
- 每次输入变化保存，提交成功才更新上次回答并清空草稿，失败保留；不得旧写覆盖新写。
- 两区独立折叠，共享 `_if_answered`、查看许可；重新打开重置，恢复草稿不算提交。
- 兼容原数据库与 AI 错题接口；清理图片必须检查草稿/初始回答引用。
- 沿用用户指定原工程目录，在独立本地分支实施；本阶段不提交推送，便于先人工测试。

## Review Focus

- 快速输入/切题/关闭与提交交错：旧草稿不能重新出现或串题。
- 事务失败：旧提交和草稿都保留，图片不被误清理。
- 数据库 v6 升级：已有题目/答题历史/其他业务均保留。
- 回顾跳页与退出：草稿持久化，折叠和查看许可重新初始化。
- 共享图片：草稿替换、题目删除、清空需保留其他引用仍使用的图片。

## Task 1: 数据迁移与 Store

**Files:** `models/WrongQuestionModels.ets`、`services/WrongQuestionStore.ets`、`services/StudyRepository.ets`、`scripts/test-wrong-questions.mjs` 及版本断言测试。

**Interfaces:** `readAnswerDraft(id):Promise<WrongQuestionContent>`、`saveAnswerDraft(id,content):Promise<void>`、`readLastAnswer(id):Promise<WrongQuestionContent|undefined>`；`WrongQuestionInput.initialAnswer?:WrongQuestionContent`；submit 原签名不变。

- [x] 先测试磁盘重开后草稿恢复/初始回答与最新提交替换/提交失败回滚/删除和共享图片保护/v6迁移；运行并观察缺失行为失败。
- [x] 新增独立 `wrong_answer_drafts`、`wrong_initial_answers` 表，版本升至 7。旧 attempts 保留，以 rowid 倒序确定最近插入提交。提交事务删草稿；替换草稿/删除时队列清理旧图片，清理检查所有引用。
- [x] 运行 Node 错题测试，更新旧数据库版本断言为 7，保留拒绝更高版本测试。

## Task 2: 回答保存服务与控制器

**Files:** 新增 `services/WrongQuestionAnswerDraftService.ets`；修改 Controller、StudyService、测试加载列表。

**Interfaces:** 草稿服务 `bind(id,content)`、`change(content)`、`flush():Promise<boolean>`、`dirty():boolean`、`acceptSubmission()`；Controller `changeAnswer(text)`、`flushAnswer():Promise<boolean>`、`requestLastAnswer()`；快照增加 `lastAnswer`、`lastAnswerOpen`、`answerSaveStatus`、`peekTarget`。

- [x] 先测试延迟写期间的连续变化/写失败重试/重新绑定/提交之后旧写不恢复；Controller 退出重开、回顾跳页、失败保留及许可共享；观察失败。
- [x] 草稿服务按题目绑定串行合并写入，Controller 在换题/提交前 flush，离开时保留草稿图片；关闭实例补存不清理。回顾只保留批改会话快照，回答内容以磁盘草稿为准。
- [x] StudyService 实现独立 lastAnswerOpen、共享 peekAllowed、带目标确认；已有答案方法保持兼容。
- [x] 运行相关测试，修改已被新需求取代的“退出清理未提交图”断言，仍验证实际删除可清理。

## Task 3: 页面接入与交付

**Files:** `screens/WrongQuestionsScreen.ets`、新阶段验收文档。

- [x] 备注之前新增上次回答区，复用 ContentView；输入回调接 Controller.changeAnswer，显示草稿保存状态，失焦补存；确认提示随目标变化。
- [x] 运行全套 `scripts/test-*.mjs`、`git diff --check`；分别构建 Harmony HAP、Android APK，核对 testOnly，复制阶段安装包到 `.local/wrong-question-notebook/`。
- [x] 独立只读代码审查；对实质问题补充失败测试后修复并重跑必要验证。
- [x] 交付本阶段变更、测试结果、安装包和逐项人工验收清单，停止等待用户测试；不提前实施导入/搜索/图片全屏/Agent。
