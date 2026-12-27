# 错题备注与逐题回顾实施计划

> **For agentic workers:** 使用 superpowers:executing-plans，在当前功能分支延续实现，不提交或推送。

**Goal:** 完成输入框内名称提示、备注自动保存和全量逐题分页回顾。

**Architecture:** Store 仅更新 notes；独立备注保存服务负责防抖和写入串行；Controller 持有固定回顾 ID 序列、当前索引与本轮草稿。页面只呈现状态和发出操作。

**Tech Stack:** ArkTS / ArkUI-X / SQLite / Node 内置测试。

**Spec:** docs/superpowers/specs/2026-11-27-wrong-question-review-pages-design.md

## Global Constraints

Android 与鸿蒙均构建；不迁移表、不改外部模型连接；不控制设备；当前未提交内容保留；不提交推送。

## Review Focus

- 防抖保存时继续输入不会被旧写入覆盖。
- 切题/返回时备注补存，失败不得静默丢字。
- 跳过未提交/未批改题目不写入批改或丢失本轮草稿。
- 切题读取失败保留原题、原页码与图片。
- n/m 始终是本轮固定集合位置，批改不增大分母。

### Task 1: 名称校验和备注自动保存

**Files:** WrongQuestionStore.ets、WrongQuestionNotesService.ets、WrongQuestionNotebookController.ets、WrongQuestionModels.ets、WrongQuestionsScreen.ets、WrongQuestionNotesEditor.ets、scripts/test-wrong-questions.mjs。

**Interfaces:** wrongQuestionFolderNameError(name): string；store.updateNotes(id,notes): Promise<void>；controller.editNotes()/changeNotes(text)/flushNotes()。

- [x] 写空白名称、备注重开持久化、快速输入及保存失败测试，验证先失败。
- [x] 实现字段校验与备注服务，500ms 防抖、失焦/离开补存、状态提示。
- [x] 相关测试通过，不改变其他题目字段。

### Task 2: 全量固定回顾序列与页面

**Files:** WrongQuestionNotebookController.ets、WrongQuestionModels.ets、WrongQuestionsScreen.ets、WrongQuestionAnswerPanel.ets、scripts/test-wrong-questions.mjs。

**Interfaces:** controller.startReview()/jumpReview(page)/nextReview()；snapshot.reviewPage/reviewTotal。

- [x] 更新旧到期队列测试为全量固定分页要求；增加任意跳页、失败重试、草稿保留及末页测试，验证先失败。
- [x] 实现全量排序、逐题展示、页码弹窗、下一题，移除回顾中夹页面底栏。
- [x] 相关测试通过，正常详情提交和返回行为不回退。

### Task 3: 验证与交付

- [x] 全量 Node 回归与独立代码检查，修复确认的问题。
- [x] 鸿蒙 assembleHap、Android assembleDebug；核对 APK 非 testOnly、资源存在。
- [x] 记录测试结果、生成固定 APK 副本和逐项人工验收说明。
