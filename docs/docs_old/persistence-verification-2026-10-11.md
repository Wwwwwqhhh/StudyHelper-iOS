# 会话与作业持久化验证记录

核验日期：2026-10-11。项目：StudyHelper；应用标识：`com.hdukk.studyhelper`。

## 实现范围

- ArkUI-X 共享 ArkTS 使用原生 `@ohos.data.relationalStore`，数据库 `studyhelper.db`，schema v1。
- 会话、完整消息、作业、活动会话指针和固定演示追问/确认状态落盘；小量模型凭证继续使用原 Preferences。
- 历史列表、切换、每页 50 条消息、二次确认删除；作业标题/课程/截止文本编辑、完成状态和二次确认删除。
- 新建/切换模型不删除历史；恢复示例仅恢复原始三个示例任务；进程中断不会自动重发模型请求。
- 数据层独立于 UI，SQL 参数绑定，读写串行，多表修改事务提交；数据库错误不删库。

代码入口见 [README 的存储设计](../../README.md#本地持久化设计2026-10-11)。真实 Agent 工具、语音、云同步、数据库加密及 iOS 不属于本次完成项。

## 构建和自动化测试

| 核验 | 结果 |
| --- | --- |
| 完整 ACE Android Debug APK 构建 | 成功；校验 assets、网络、Preferences、关系型数据库原生库 |
| Android 原生库 ABI | arm64-v8a、armeabi-v7a、x86_64 均存在；本轮运行 x86_64 |
| Hvigor HarmonyOS Debug 签名 HAP 构建 | 成功；使用本机原有开发签名，没有修改签名材料 |
| 五组 Node 测试 | 132/132 通过，包括 20 项真实 SQLite 仓库测试和模型上下文恢复测试 |

单元测试运行项目实际仓库逻辑，不是只测试 JSON mock；但 Node SQLite 不等于原生平台适配验证，故另外执行下列模拟器流程。

## 两端实际运行

| 项目 | HarmonyOS | Android |
| --- | --- | --- |
| 模拟器 | Pura 90 Pro，`127.0.0.1:5557` | medium_phone，API 36 x86_64，`emulator-5554` |
| 安装方式 | 指定设备 `hdc install -r` | 指定设备 `adb install -r` |
| CRUD/历史主流程 | 24/24 通过，包含 7 次进程冷启动 | 24/24 通过，包含 7 次进程冷启动 |
| 追问/待确认恢复流程 | 17/17 通过，包含 5 次进程冷启动 | 17/17 通过，包含 5 次进程冷启动 |
| 实际画面检查 | 已查看会话、历史、编辑和待确认截图，界面正常 | 已查看会话、编辑和待确认截图，界面正常 |

主流程检查保存消息 → 强制停止/重启 → 恢复当前会话 → 新建不删旧历史 → 切换旧会话；并检查作业增添、编辑、完成筛选、删除取消/确认，以及会话删除取消/确认和重启后不复活。

补充流程检查固定作业演示的追问阶段、待确认卡片、取消和确认结果在进程重启后恢复。这里不是让大模型解析自然语言并调用真实工具。

合计每端 41 项界面断言、12 次应用进程冷启动；两端截图均已实际查看，并非只依据 UI 节点或构建成功判断。

实际截图：[鸿蒙编辑后作业](screenshots/persistence-harmony-edited.jpeg)、[安卓编辑后作业](screenshots/persistence-android-edited.png)、[鸿蒙重启后的待确认卡片](screenshots/persistence-harmony-pending.jpeg)、[安卓重启后的待确认卡片](screenshots/persistence-android-pending.png)。

最终产物 SHA-256（仅核验摘要，不把安装包或签名上传仓库）：

```text
entry-default-signed.hap  6091E3E09664767B9EAFD6394BE48DE2601B38C867F826DCEBDF0AB9911CACF9
app-debug.apk           E5F631F3203A077E894308FB5649A0BFD1BA5D8C88E868CF98ED67B2B3D3CCBE
```

可复验命令（PowerShell 7；先安装最新产物；使用未配置云端模型的模拟器）：

```powershell
pwsh -NoProfile -File ./scripts/persistence-smoke.ps1 -Platform Android -Serial emulator-5554
pwsh -NoProfile -File ./scripts/persistence-smoke.ps1 -Platform Android -Serial emulator-5554 -DemoFlowOnly
pwsh -NoProfile -File ./scripts/persistence-smoke.ps1 -Platform Harmony -Serial 127.0.0.1:5557 -DeviceToolPath '自己的 hdc.exe 路径'
pwsh -NoProfile -File ./scripts/persistence-smoke.ps1 -Platform Harmony -Serial 127.0.0.1:5557 -DeviceToolPath '自己的 hdc.exe 路径' -DemoFlowOnly
```

截图/日志默认位于临时目录，不提交用户数据库、模型配置、API Key 或签名。本轮诊断目录为 `%TEMP%/StudyHelper-persistence-20261011`。输出 `PASS ... 本地记录读取失败` 是断言该错误文案**不存在**，不是出现数据库错误。

## 现场发现并修复的问题

1. **原生 RDB 未提交读不可见。** 最初创建会话后在同一事务中回读该行，原生查询连接看不到尚未提交的插入，报 `Conversation no longer exists`。改为返回明确构造的数据，等事务提交后才交给 UI；不会依赖桌面 SQLite 的连接行为。
2. **编辑后卡片未刷新。** 原作业列表 key 只有 ID/完成状态，标题、课程和截止文本修改后复用旧卡片。key 改为完整作业内容，使 ArkUI 明确重建已修改的卡片；先提交数据库再更新 UI。
3. **Android 原生确认框按钮无障碍缺失。** 原生 AlertDialog 按钮能画出，但无障碍树未暴露取消/删除节点。改用共享 `DeletionConfirmation`，二次确认保留，两端可见且可自动化定位。
4. **测试工具的输入/点击误判。** Android 一次注入整串文字曾漏字；改为逐字输入并核对。滚动区外节点可能仍出现在界面树中，定位时增加可见区域检查。HarmonyOS 截图工具要求 `.jpeg`，保存后检查文件确实存在。

## 数据安全和验证边界

- 不卸载、不 Wipe Data、不清除应用数据；只强制停止自己的应用，不操作 USB 真机。
- Android 原来已有模型配置。为避免付费请求，仅在模拟器内部备份原运行时 JSON，临时使用空配置，测试结束用 `finally` 恢复原文件；Preferences 密钥不清除、不输出。鸿蒙使用原空配置。
- 最终再次读取两端原生数据库副本核对：均只剩原始 3 项示例作业（1 项已完成），测试作业已清理；安卓已恢复原模型配置并创建可继续输入的云端会话，鸿蒙保留新模拟会话。没有发送新的云端请求。
- 测试仅删除本轮创建的测试作业和测试会话；调试过程中生成的测试作业也定向清理，原三个示例任务保留。
- schema 未来版本拒绝读取、事务故障注入/回滚、121 条消息分页、超 8 KB Unicode 长文本和磁盘关闭/重开在桌面真实 SQLite 测试中验证；没有伪称所有异常均在模拟器注入过。
- 本轮没有新增真实云端模型调用或服务端同步测试；模型上下文恢复使用已有服务和受控网络测试。真实供应商多轮回复需团队另行验证。
- 进程冷启动说明数据不依赖页面内存，不等于卸载后恢复。未覆盖所有真机、GPU、系统升级、存储空间不足和数据库损坏情况；iOS 暂未测试。
