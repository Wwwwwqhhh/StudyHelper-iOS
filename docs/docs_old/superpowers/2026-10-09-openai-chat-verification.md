# OpenAI 兼容文本接入验证

日期：2026-10-09。用户授权读取给定网关的可用模型列表并选择模型；接口列表返回 HTTP 200，个人 debug 配置选用 `qwen3.8-flash`。电脑侧 Chat Completions 与 Android 应用内问答均成功。未验证网关归属、计费或免费额度。

## 实际验证

- Node.js 24.14.1 执行 `node --test scripts/test-ai-config.mjs scripts/test-ai-chat.mjs`：72 项通过，0 失败。直接运行去除类型的生产 ArkTS，覆盖配置、请求、错误、六轮历史、取消后的旧回复隔离、有效且有界的业务 JSON、UTF-8 解码。
- `scripts/build-android-debug.ps1`：完整清理并构建 APK 成功。包内 arm64-v8a、armeabi-v7a 均有 HTTP 和 Preferences 库，脚本的实际产物检查通过。现有 Gradle abiFilters 优先于 ACE x86_64 参数；模拟器支持 ARM 转译，因此本次成功运行的是 arm64 包。
- `ace build hap --debug`：成功生成 unsigned HAP。初次只验证编译；后续在本机鸿蒙模拟器安装、启动、密钥保存、真实网络问答与重启读取均通过。仍未验证鸿蒙真机和个人签名。
- Android `StudyHelper_API36` / emulator-5554：安装最终 APK，冷启动后读取已有私有密钥，学伴页面显示云端模式；发送“什么是数据库主键？”获得真实中文回答，去除调试日志后再次验证成功。此前连续追问得到 SQL 主键建表示例；重启仍保留密钥，对话按设计清空。
- 扫描最终 APK / unsigned HAP 的解压内容：没有用户提供的完整密钥，也没有凭证资源文件。扫描 Git 变更和运行日志未发现完整密钥。个人连接文件及电脑探测凭证均被 Git 忽略。
- 独立代码审查发现业务上下文直接截断会丢失有效 JSON 和计数，已增加有界上下文构建器与回归测试；README 启动说明同步修正。

## Android 故障根因

本机增量编译的 `module_collection.json` 只包含这次变更的文件，完整依赖被遗漏。缺少 `libdata_preferences.so` / `libnet_http.so` 时，日志显示 native module 无法加载，随后 `getPreferences` / `createHttp` 读取 undefined。这不是模型认证协议错误。`ace clean` 后完整编译重新收集依赖，Android 真正问答通过。完整构建脚本同时检查 APK 原生库，防止只凭编译成功误判接入完成。

早期模拟器自动输入还在密钥前多输入一个字符，造成真实 HTTP 401；修正测试设备私有存储中的输入后认证成功。程序不自动修改用户密钥。配置 UTF-8 解码采用经过测试的纯逻辑，以减少额外原生依赖。

## 当前范围

提供 OpenAI Chat Completions 非流式文本问答、运行时密钥设置和有限的内存上下文；可改配置文件切换兼容服务。通用模板没有固定模型。Anthropic Messages、录音/ASR/TTS、Agent 工具执行与对话持久化未实现。回复目前以普通文本显示，可能包含模型返回的 Markdown 标记。私有 Preferences 不是硬件加密保管；正式发布应由服务端保存平台密钥。

构建日志与截图保留在本机忽略的 `.superpowers/sdd/2026-10-09-openai-chat/`，不公开凭证。

## 鸿蒙模拟器后续复验

用户反馈 DevEco 能启动手机模拟器，但 App 无法运行。IDE 构建日志在 `CompileArkTS` 阶段报 `Cannot find module '@ohos/hvigor'`，调用栈位于内置 Hvigor 的 `worker-action.js`；运行记录为 `Launch failed`。模拟器里此前的旧版原型实际可启动，尚未安装新增 API 功能的版本。

当时使用正确 SDK 环境重新创建 Hvigor daemon 后，按 IDE 的同一组 `--mode module ... assembleHap --parallel --incremental --daemon` 参数构建成功。后续相同错误再次出现，说明仅重启后台进程是临时恢复，不能据此断言根因只是旧进程状态；进一步定位和修复见下文。

随后用 HDC 更新安装 unsigned HAP（本机模拟器允许安装），`aa start` 成功；启动日志为 `AI config status: configured`。通过密码设置界面保存该设备的密钥，发送“什么是数据库主键？”获得真实回答；强制停止并重新启动后，密钥仍可读取，云端模式就绪。无障碍布局与应用日志未发现完整凭证。鸿蒙与 Android 存储独立，设置 Android 密钥不会自动设置鸿蒙密钥。

## 学伴重新进入时的滚动位置

按用户要求，切换到学伴后复用延迟滚到底部的逻辑；延迟回调检查页面仍处于学伴且未销毁。Android 长对话复验：旧版切回显示对话开头；新版从今日、课表、作业页返回均恢复到最新回复的底部，与收到回复后的底部位置一致。HAP / APK 构建通过；本次鸿蒙模拟器未启动，未重复验证鸿蒙端滚动。对照截图保留为本机 `scroll-red-reentry.png` / `scroll-green-reentry.png`。

## Hvigor 模块入口的后续修复

21:34 的 DevEco 日志再次报 `worker-action.js` 无法加载 `@ohos/hvigor`。本机 SDK 的 Hvigor 6.26.4 核心文件存在，主进程通过项目缓存中的目录链接解析模块；并行编译插件却给工作线程传入 `preludeDeps: ['@ohos/hvigor']`，物理 SDK 工作线程的模块查找路径中没有核心包的同名入口。独立 Node 工作线程从同一 `worker-action.js` 路径解析模块时，修复前稳定复现 `MODULE_NOT_FOUND`。

新增项目构建插件 `hvigor/worker-modules.ts`，由根 `hvigorfile.ts` 注册。它动态解析本次构建使用的核心目录，在被 Git 忽略的 `.hvigor/worker-node-modules/@ohos/hvigor` 建立链接，并更新被新工作线程继承的 `NODE_PATH`。只更新链接，不覆盖真实目录；不修改受系统权限保护的 SDK 安装目录。保留 IDE 默认的并行、增量和 daemon 参数。

修复后的独立工作线程解析到 SDK 核心 `index.js` 并实际加载成功。三轮清理后完整 HAP 构建均通过，`CompileArkTS` 均真正执行：首次 4.298 秒、同一 daemon 再次 3.899 秒、删除生成的链接并重启 daemon 后 3.999 秒。第三轮自动重新生成链接。最终 HAP 通过 HDC 更新安装，`aa start` 成功，进程持续运行，截图确认应用首页显示“云端问答”。72 项现有测试再次通过。验证限于当前工具链和本机模拟器。

Android 完整构建脚本也再次通过，主模块与 ohosTest 的 ArkTS 均重新编译，APK 中 arm64-v8a / armeabi-v7a 的 HTTP 和 Preferences 库检查通过。本轮未重复 Android 安装和 UI 验证。
