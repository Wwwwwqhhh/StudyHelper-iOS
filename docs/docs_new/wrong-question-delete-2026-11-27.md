# 单题删除交付（2026-11-27）

## 操作与边界

进入任意错题夹，在错题卡片右侧点击圆角三点菜单 → 删除 → 核对题目标题 → 确认。其余卡片区域仍进入详情。取消、点击设备返回均不删除。

确认后永久删除这道错题及全部答题记录，清理题干/回答的应用私有图片副本；夹及其他题目保留，不删除相册原图。仍被其他题或答题记录引用的图片保留，文件清理失败保留队列供再次进入时重试。

手动、AI、学习通来源单题均可删除；学习通错题夹本身仍遵循原有规则。若之后主动从学习通重新导入同一道题，可以再次导入。

## 人工验收

1. 点击三点只弹菜单，不进入详情；其他区域仍正常进入。
2. 点删除出现题目标题与不可恢复提示；取消/返回后题和数量不变。
3. 确认后该题消失、数量减一；其他题仍可作答、跳页、编辑备注。
4. 删完最后一道题，夹保留为空，回顾显示空状态；重启不恢复删除题。
5. 历史测试包为旧快照，请使用本次 delete 版本。

## 验证与交付

- 全量回归 **607/607 通过**，0 失败、0 跳过；错题领域与页面操作测试 45 项。新增五项删除测试先失败再通过，覆盖删除重开持久化、答题关联/共享图、事务回滚、错误夹归属与学习通单题、辅助刷新失败、取消/确认。日志 `.local/wrong-question-notebook/delete-all-tests.log`。
- 独立代码检查未发现本次增量的明确问题。设备菜单弹出、点击传播及实际显示未操作，需按上方步骤人工验收。
- 鸿蒙 assembleHap 通过，45.223 秒，输出 `entry/build/default/outputs/default/entry-default-unsigned.hap`，52,929,637 字节，尚未配置签名。日志 `.local/wrong-question-notebook/delete-hap.log`。
- Android assembleDebug 通过，1 分 1 秒。主模块、图标/样例资源与三架构原生依赖共 33 项检查通过，`testOnly` 未开启。日志 `.local/wrong-question-notebook/delete-android.log`。两端仍有既有平台能力/弃用警告。

最新 Android 测试包：

`D:\NotSystem\my_files\xiaoqihezuo\StudyHelper\.local\wrong-question-notebook\StudyHelper-Android-wrong-notebook-delete-20261127.apk`

189,117,303 字节；SHA-256：`9F4B1778C808ED14309B51DFB60F0CDD78E809DA42569FD4C1433DD300BDF2F3`。

标准输出 `.arkui-x/android/app/build/outputs/apk/debug/app-debug.apk` 也已更新。

此次用户已授权提交并推送此前全部错题本成果（科目夹、原图录入、答题批改、逐题回顾、自动备注、示例、AI 预留接口、实验性学习通读取及单题删除）；仅推送 `feature/wrong-question-notebook-20261127`，不覆盖主分支、不强推。源码、测试、文档参与提交；本机配置、安装包、日志和无关崩溃转储保留本地，不上传。
