# Android 启动修复验证

日期：2026-10-11。仅操作本机 `emulator-5554` / `medium_phone`，未清除应用数据、修改签名或请求真实模型。

## 现场原因

- Android API 36 / x86_64 模拟器安装的 APK 有 0 个 `assets/` 文件，只有 ARM 引擎库。
- `logcat` 报 `bundleInfo_ is nullptr`、`runtime_ is nullptr`、`stage is nullptr`，没有项目页面加载成功记录。
- 无障碍树只有 6 个系统节点，截图是纯白页面。这次是模块、ArkTS 与资源缺失，不能归因为 Vulkan。
- DevEco / Hvigor Clean 删除生成的跨端 assets。原 Android Gradle 工程没有资源准备或校验步骤，随后 Android Studio 可以成功打出不含 ArkTS 页面的 APK。

## 修复范围

- `android/app/build.gradle` 的 ABI 列表加入 `x86_64`，并应用 `android/arkui-x.gradle`。
- Android Gradle 在对应构建类型的 `pre*Build` 前执行 ACE `build bundle`，准备 ArkTS、资源、JAR 和原生库。ACE APK 构建跳过重复准备，仍执行校验。
- 必须检测到 ACE 的 bundle 编译成功标记，并验证非空 `module.json`、`modules.abc`、应用/系统资源索引与三种 ABI 的引擎、网络、Preferences 和文件组件；缺失即中止打包。
- 完整 APK 构建脚本增加资源验证，将目标 x86_64 引擎缺失改为错误。
- 增加应用进程冷启动脚本，保留私有模型配置和密钥；不自动发起对话。

资源准备使用 [ACE 官方 bundle 构建命令](https://github.com/arkui-x/cli#ace-build)，不从 Android Gradle 内再次调用 APK 构建，避免递归。

## 已完成验证

| 验证 | 结果 |
| --- | --- |
| 模拟缺资源并跳过准备步骤 | `verifyArkUiXDebug` 明确失败，阻止空壳 APK |
| 模拟编译失败但进程退出码为 0 | `prepareArkUiXDebug` 因没有成功标记而失败，不接受旧资源掩盖编译错误 |
| 普通 Gradle `:app:assembleDebug` | 自动生成跨端资源并完成 APK 构建 |
| DevEco Clean 后直接 Android Gradle 构建 | 确认 assets 被删除后，自动重新编译和恢复，构建成功 |
| 完整 `scripts/build-android-debug.ps1` | 成功；ACE 触发 Gradle 时自动准备任务被正确跳过，无递归 |
| APK 内容 | 346 个 assets；模块、ABC 与资源索引齐全；ARM64、ARM32、x86_64 引擎与关键插件齐全 |
| 安装结果 | 覆盖安装成功，系统选择 `primaryCpuAbi=x86_64` |
| 三次应用进程冷启动 | 三次 `LaunchState: COLD`，页面节点与真实截图正常 |
| 关闭模拟器后完整启动 | 同一 AVD 使用 `-no-snapshot-load -no-snapshot-save` 启动，页面节点与截图正常，无 Wipe Data |
| 纯逻辑测试 | 配置、聊天、运行时配置与连接设置四组，共 111 项通过 |

修复后日志出现 `Ability onCreate`、`Succeeded in loading the content.`、`LoadPage Success`、`AI config status: configured`；无障碍树可读到 52 个页面节点。截图仍需人工查看，不能只凭节点认为渲染成功。

## 复验方式

Android Studio 同步 Gradle 后，选择 `StudyHelper Android` 和指定模拟器运行。或在根目录执行完整构建脚本后安装 APK，再运行：

```powershell
./scripts/android-startup-smoke.ps1 -Serial emulator-5554 -Cycles 3
```

此脚本只测应用进程冷启动，不自行关闭模拟器；完整模拟器冷启动另通过 Device Manager 的 Cold Boot 执行。截图默认保存到 `%TEMP%/StudyHelper-startup-smoke`。

## 限制

- 本机 ACE 26.0.0.28 额外导出 `ace_assets` 时会打印 `ReferenceError: newContinue is not defined`。Android 目录的文件在此之前已生成；校验以实际输入为准，未修改 SDK 文件。可用完整 APK 构建脚本绕过这段额外导出。
- 这次没有将所有 GPU、Vulkan、Quick Boot 快照或 ARM 真机兼容问题标记为解决；需要继续在实际目标设备上扩测。
