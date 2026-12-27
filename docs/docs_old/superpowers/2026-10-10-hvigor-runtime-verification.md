# Hvigor 旧进程自动迁移验证

日期：2026-10-10。用户要求消除团队成员拉取模块修复后仍需手动停止编译后台进程的步骤，批准通过统一 Node 启动参数触发 Hvigor 自带的进程替换机制。

## 改动与作用范围

在 `hvigor/hvigor-config.json5` 中设置 `nodeOptions.maxSemiSpaceSize: 32`，保留现有 `hvigor/worker-modules.ts` 模块入口插件。本机工具链为 Hvigor 6.26.4 / Node.js 24.14.1，原默认启动参数是 `--max-semi-space-size=16`。

SDK 的 `calcChildExecArgv` 读取此公开配置并生成 Node 启动参数；daemon 工厂比较启动参数的指纹，不匹配时自动替换旧进程。这使原参数下残留的进程退出，新线程能够加载模块修复。后续参数保持不变，继续复用新进程。32 表示 V8 半空间大小（MiB），不是整个 Node 进程的内存上限，也不是 SDK 补丁版本号；不要反复修改它来触发重启。

这项配置针对当前共享配置从默认参数迁移的场景。模块入口问题仍由现有构建插件规避，未修改 SDK 源码或安装目录；工具链升级后需重新验证。

## 本机验证

- 修改前直接调用 SDK 的参数计算器，实际返回 `--max-semi-space-size=16`；自动迁移参数断言失败。修改后返回 `--max-semi-space-size=32`，同一断言通过。
- 保留旧进程并直接构建，全程未执行 `--stop-daemon`。首次日志明确显示 `isNodeEnvChanged: true` 和自动创建替代进程；记录的旧进程退出。SDK daemon 注册信息确认新进程 PID 为 86636、状态为 idle。
- 按 DevEco Run 的 `--mode module ... --parallel --incremental --daemon` 参数，连续三次清理并构建 HAP，均 `BUILD SUCCESSFUL`。每次 `CompileArkTS` 都实际执行，耗时分别为 22.669、3.768、37.148 秒；后两次没有创建新 daemon，第三次结束时实际 daemon 进程仍然存在。构建耗时有波动，本轮不是性能基准测试。
- Node 执行现有模型配置和文本问答测试：72 项通过，0 失败。
- 执行项目 Android 完整构建脚本，ArkTS 编译和 Gradle 构建均成功，APK 生成成功；原生组件校验确认包含 `arm64-v8a`、`armeabi-v7a`。构建脚本退出码为 0。

构建日志和进程记录保留在本机忽略的 `.superpowers/sdd/2026-10-10-hvigor-runtime/`。本轮使用 IDE 的构建参数进行命令行验证；没有在室友电脑直接操作，也未重复模拟器安装或问答 UI 验证。
