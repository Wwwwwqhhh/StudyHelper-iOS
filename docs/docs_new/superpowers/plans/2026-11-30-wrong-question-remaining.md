> 此为2026-11-30的历史实施记录；本次复原与验证以 [2026-12-01验收说明](../../2026-12-01-wrong-question-reapply.md) 为准。

# 错题本剩余要求执行计划

> **For agentic workers:** Use superpowers:dispatching-parallel-agents for disjoint domains; root integrates shared models, database and controller. 不提前停止在单个阶段。

**Goal:** 完成用户已确认、上轮遗漏的全部错题本改造。
**Architecture:** 页面/图片查看器、学习通批量采集、LangGraph 选题三个独立域并行；主执行维护共享 Store、模型、Controller 及集成验证。
**Tech Stack:** ArkTS/ArkUI-X、SQLite/RDB、现有 LangGraph.js、学伴模型服务。
**Spec:** `../specs/2026-11-30-wrong-question-import-review-design.md`。

## Global Constraints

保留第一阶段未提交改动；不操作设备、不提交推送、不碰 crash dump。使用原项目目录与当前功能分支。登录复用已有作业 Web 会话和读取方式；未知站点结构不能宣称已真实验证。模型接入现有图与 API。

## Review Focus

- 读取已完成作业时详情/下载/模型调用都为 0。
- 单题删除后重读只补回缺失题，不覆盖其他本地编辑。
- 图片查看在批改面板、答案、上次回答内均有效，手势不误关；返回先关闭查看器。
- 搜索不改变题量/排序，卡片少时仍从顶部排。
- Agent 数量/归属/重复/取消验证；失败仅经用户选择回退本地排序。

## Task 1: 页面与图片（独立文件）

- [x] 先增加顶部布局、搜索服务、图片变换测试并观察失败。
- [x] 页面搜索回调接 Controller 的变化合并筛选，原始数组不变；加入五档图片资源、右上回顾入口及题量弹窗。
- [x] 通用图片查看器与 ContentView/GradingPanel 接通，支持缩放旋转拖动及单击/返回关闭。

## Task 2: 学习通采集（独立文件）

- [x] 重用/抽取作业页面读取适配，原生课程多选、搜索、按账号记忆；需要登录才显示 passport2 网页。
- [x] 服务先查作业账本再请求详情，完整处理一份作业后原子记录；下载前题目去重，保留初始回答与答案图片/批语。
- [x] 标题走学伴模型图，失败保存后备标题并可单独重试。HTML 与假端口验证请求次数和失败重试。

## Task 3: Agent 回顾（独立文件）

- [x] 新 LangGraph 模型/工具循环及 ArkTS 服务，工具限定夹内查询；测试真实图工具链、无效计划及取消。
- [x] 题量 1..总量、固定本轮，API 失败明确返回并由 UI 提供用户选择本地回顾。

## Task 4: 主执行共享数据集成

- [x] Store 增加错题作业账本/选择记忆、来源关联、答案图片/标题待重试；旧库兼容迁移及删除/清空联动。
- [x] Controller 增加延迟合并搜索快照、可选题量回顾和计划端口；保留草稿/许可逻辑。
- [x] 统一接入屏幕与端口；全套测试、两端构建、安装包 testOnly/资源检查、独立审查与遗漏核对。
- [x] 更新验收文档、输出最新安装包；明确真实账号与手势须用户人工验证。
