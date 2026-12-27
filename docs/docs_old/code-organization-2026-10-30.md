# 入口与存储职责拆分（2026-10-30）

本次为结构重构，目标是让页面布局和各业务流程可以独立维护，不以文件拆分宣称启动或运行速度提升。

## 入口分工

`entry/src/main/ets/pages/Index.ets` 从 1283 行减至 700 行，保留 ArkUI 响应式状态、生命周期、导航、界面布局和事件转发。

| 新模块（`entry/src/main/ets/application/`） | 职责 |
| --- | --- |
| `CourseActions.ets` | 当前周与日期定位、课表导入确认、回执处理、清空课表和上课时间保存 |
| `TaskActions.ets` | 作业增删改、完成状态、草稿及演示作业确认与取消 |
| `AISettingsActions.ets` | 模型列表、连接设置、密钥草稿清理和工具开关立即保存 |
| `ChatActions.ets` | 消息发送、回答持久化、失败重试及取消代次校验 |
| `ConversationActions.ets` | 会话恢复、新建、切换、历史分页和删除 |

每个模块通过本文件声明的 `*Host` 接口访问所需状态与回调，不导入 `Index`，不创建另一份页面状态。入口现有 `@State`、子组件 `@Link` 绑定保持原样；同步调用仍同步修改原状态，异步操作返回原流程的 Promise。

未落盘回答类型移至 `models/StudyAppModels.ets`，由入口与聊天模块共用。模块内的辅助调用直接完成；跨职责操作经入口的事件转发协调。

## 存储分工

`services/StudyRepository.ets` 从 530 行减至 384 行，继续提供现有公共接口，并负责初始化、会话、消息和作业。

- `services/CourseScheduleStore.ets`：课表、上课时间、导入动作与回执的数据库逻辑。
- `services/StudyDatabaseAccess.ets`：共享串行队列与事务提交、回滚。

主仓库与课表存储使用**同一个** `StudyDatabaseAccess` 实例，读取也进入同一队列。初始化迁移已在外层事务中执行，因此内部 `writeTimetableData` 不再加入队列，避免等待自身事务。数据库仍为版本 4，没有新增表、迁移或数据重写。

## 验证

新增 `scripts/test-app-actions.mjs`，直接执行应用使用的五个模块，覆盖：

- 课表保存顺序、首次保存、回执确认、失败保留旧课表。
- 作业写入失败保留原值和草稿。
- 工具开关立即保存及失败后恢复实际配置值。
- 已取消代次的回答不得落盘；重试只写入回答，不重复请求模型。
- 用户消息无法落盘时不得发送模型请求。
- 历史公式原文及模型变更后的只读状态。
- 真实 SQLite 中跨课表、会话、作业的队列顺序和回滚后恢复。

完整回归 **344/344 通过**。已有存储测试加载器随模块路径更新，原断言保留。测试日志：`.local/refactor-full-tests.log`（忽略上传）。

Android APK（arm、arm64、x86_64）经清理后完整构建成功，HarmonyOS HAP 构建成功。日志为 `.local/refactor-apk.log` 和 `.local/refactor-hap-final.log`。HAP 为未签名调试产物，未验证真机签名安装。

首次拆分时只完成回归与构建；随后已补充 Android、HarmonyOS 模拟器的启动、内存、原生数据库和功能实测，见 [运行对比报告](runtime-benchmark-2026-10-30.md)。未向真实模型发送测试请求。
