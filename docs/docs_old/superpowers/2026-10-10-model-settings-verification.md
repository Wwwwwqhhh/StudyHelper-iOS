# App 内模型连接设置验证

日期：2026-10-10。用户确认在现有 OpenAI 兼容连接设置中增加 URL、API Key、模型检索及点击保存；本轮修改仅留在本地，未提交或推送。

## 使用与实现

- 空白模板也显示“学伴 → 连接设置”。输入 HTTPS API 基础地址或完整 `/chat/completions`、`/models` 地址及 API Key，点击“获取模型列表”，搜索并点击所需文本对话模型即可保存。
- `AIConnectionService.ets` 用认证 GET 请求读取 `/models` 的 `data[].id`，校验、去重并排序。编辑 URL/密钥或关闭设置时取消旧检索，过期响应不会成为可保存的模型列表。不从模型名称推断语音或工具能力。
- `AIConfigRuntimeStore.ets` 把通用 JSON 写入 `<Ability.filesDir>/ai-config.runtime.json`，写临时文件、同步并核对实际内容后重命名替换。密钥由 `AICredentialStore.ets` 单独保存于私有 Preferences；JSON 只包含凭证编号。先保存新凭证，再提交配置，失败保留旧配置；成功提交后尽力清理旧运行时凭证。
- 运行时配置优先于 debug 个人资源配置和共享模板。保存立即切换并开始新对话，重启/覆盖安装后继续使用。鸿蒙与 Android 各自保存，卸载或清除应用数据后需要重新配置。不能从运行中的 App 修改开发电脑上的源码资源文件。

## 验证证据

- 先增加检索/保存测试，缺少新服务时断言失败；实现后通过。随后测试发现部分写入会覆盖原文件，增加实际内容核对后通过；旧凭证清理测试也经历失败到通过。
- `node --test scripts/test-ai-config.mjs scripts/test-ai-chat.mjs scripts/test-ai-connection.mjs scripts/test-ai-runtime-store.mjs`：103 项通过，0 失败。覆盖认证 GET、URL 整理与非法输入、HTTP/网络/格式错误、列表去重、过期响应、保存/重启加载、写入失败保留旧模型、真实临时文件的部分写入和重命名失败、提交后的旧凭证清理。文件测试使用 Node 原生 API 适配器，另有下述 Android 原生运行验证。
- 最新鸿蒙 `clean assembleHap --parallel --incremental --daemon`：34 个任务实际执行，`BUILD SUCCESSFUL`，退出码 0。项目未配置个人签名，本轮未安装鸿蒙 HAP 或验证鸿蒙模拟器界面。
- 最新 Android 项目完整构建脚本成功，退出码 0；APK 原生组件校验包含网络、Preferences 和新增的 `libfile_fs.so`。现有 Gradle ABI 配置仍为 `arm64-v8a`、`armeabi-v7a`，本机模拟器使用 ARM 兼容运行能力。
- Android 模拟器实际取得个人接口返回的 262 个模型，搜索并选择已有文本模型，页面提示切换成功。实际私有 JSON 已生成且不含提供的密钥。强制停止并重新启动后，新快照确认所选模型和密钥恢复，密码框隐藏显示已保存密钥。
- 使用最新 APK 再次选择模型，实际私有 JSON 被替换，新凭证存在于 Preferences，旧运行时凭证编号已移除。随后发送内置“什么是数据库主键？”问题，页面收到真实学术回答。
- 为检查空白模板，将模拟器配置临时备份并替换为空白模板；新快照确认原型模式仍显示“连接设置”，可以打开 URL/API Key 表单。验证后恢复原设置，未清除应用数据。
- 独立代码检查发现旧凭证累积问题，修复并补充回归测试后复查通过。验证目录的 XML/日志扫描未发现提供的 API Key。

构建日志和原生 UI 记录保存在本机忽略目录 `.superpowers/sdd/2026-10-10-model-settings/`。模型列表仅表示接口列出的模型，实际文本对话权限、额度和能力仍以服务端响应为准。本轮没有加入 Anthropic、真实语音或 Agent 工具执行。
