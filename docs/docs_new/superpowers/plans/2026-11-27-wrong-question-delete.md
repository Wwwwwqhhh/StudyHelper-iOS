# 单题删除与功能分支交付计划

> **For agentic workers:** 使用 superpowers:executing-plans 延续当前功能分支；用户已授权完成后提交推送，不需重复询问。

**Goal:** 补齐错题夹内单题删除，并交付全部错题本增量。

**Architecture:** Store 事务删除及图片清理队列；Controller 更新列表/数量；卡片菜单与确认弹窗仅发出操作。复用共享图片引用保护。

**Tech Stack:** ArkTS / ArkUI-X / SQLite / Node 内置测试。

**Spec:** docs/superpowers/specs/2026-11-27-wrong-question-delete-design.md

## Global Constraints

只推送 feature/wrong-question-notebook-20261127，不更新主分支、不强推；不上传 .local 配置、构建产物、无关崩溃转储。不安装或控制设备。

## Review Focus

夹归属错误不得删除；删除失败整体回滚；共享图片不误删；取消不写数据；提交成功后的辅助刷新失败不重复删除。

### Task 1: 删除闭环

**Files:** WrongQuestionStore.ets、WrongQuestionNotebookController.ets、WrongQuestionCard.ets、WrongQuestionsScreen.ets、scripts/test-wrong-questions.mjs。

**Interfaces:** store.deleteQuestion(folderId,id): Promise<void>；controller.deleteQuestion(id): Promise<boolean>；card.onDelete(id)。

- [x] 新增五项删除行为测试，验证接口缺失先失败。
- [x] 实现事务、卡片三点菜单、弹窗确认及列表刷新；45 项领域测试通过。
- [x] 全量回归、独立检查与 Android/鸿蒙构建通过。

### Task 2: 推送

- [x] 记录最新包和验收步骤；仅暂存本次错题本相关文件并检查敏感配置及非源码文件。
- 最终交付动作：提交当前功能分支，普通 push，核对本地/远程提交号一致且主分支不变；执行结果以 Git 提交与远程分支为准，写入本机执行记录。
