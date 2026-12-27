> 本文记录早期系统语音识别方案。2026-11-19 已改为按需下载的 Paraformer 本地识别，当前行为与验证请见 [更新说明](../docs_new/speech-paraformer-2026-11-19.md)。

# 双端系统与云端语音输入（2026-11-08）

## 使用方式

1. 在学伴输入框点麦克风即可按默认方式开始录音。初始为系统识别，可在右上角“设置 → 语音识别设置”改为云端识别。
2. 系统模式使用设备提供的中文语音服务。Android 优先设备端引擎，否则使用系统默认服务（该服务可能联网）；HarmonyOS 使用 CoreSpeechKit 中文离线引擎。没有服务或资源时明确报错，不填固定示例。
3. 云端模式优先使用单独保存的语音配置。没有单独配置时，复用当前聊天连接的地址和密钥。千问和 Groq 自动选择转写模型，其他服务可在“设置 → 语音识别设置”补填模型。千问使用兼容的 `/chat/completions` 音频转写格式，通用接口使用 `/audio/transcriptions` 上传 WAV 并读取 JSON `text`。
4. 在输入框看到「录音中」后说话，再点同一个按钮停止。准备和识别期间可点「取消」。单次最长 30 秒，云端模式在录音结束后上传。
5. 识别完成后自动在原草稿后换行追加。合计超过 300 字时保留原草稿，转写文字可在输入框旁精简后再追加。检查或编辑草稿后手动发送。

云端转写与当前聊天接口的协议、主机和端口相同时，优先读取当前聊天 API Key，可将语音密钥留空。使用其他服务时，填写其独立的 API Key。保存配置不自动发测试请求。取消、关闭、返回、组件销毁、页面切换或应用退到后台时停止录音、取消请求并使迟到回调失效。系统录音失败后，可重新选择识别方式并录音。

## 实现分工

- `components/ChatComposer.ets`：输入框内录音状态、语音转写追加和热词替换。
- `components/SpeechSettingsSheet.ets`：云端地址、模型、密钥的独立设置。
- `services/SpeechSession.ets`：权限、录音、30 秒上限、取消代次、最终结果及超时控制。
- `NativeSpeechCapture.ets`：两端共享 AudioCapturer，16 kHz、单声道、16-bit PCM；停止并释放资源。
- `AndroidSystemSpeech.js` 与 Android `SpeechBridge.java`：通过平台桥接实际调用 SpeechRecognizer。创建、停止和销毁引擎调度到 Android 主线程，旧 session 回调不得更新新会话。
- `HarmonySystemSpeech.js`：实际调用 CoreSpeechKit，等待 onStart 后采集 PCM，以 640 字节帧每 20 ms 提交，完成后 shutdown。
- `NativeSpeechLoader.js`：按平台延迟导入两个原生适配器，避免在 Android 初始化 HMS 模块或在 HarmonyOS 初始化 Android 桥接。
- `SpeechProtocol.ets` / `SpeechCloudTransport.ets`：PCM→WAV、multipart 请求、结果与错误校验；不使用文本聊天请求适配器。音频只暂存内存，不保存录音文件、不记录音频或转写内容到日志。
- `SpeechConfigStore.ets`：元数据临时文件校验并原子替换，密钥单独放应用私有 Preferences。先写新凭证，再提交配置指针，提交失败时旧配置/凭证可用；清除只影响语音配置。
- `SpeechLifecycle.ets`：后台与视图销毁取消录音；只释放本次资源。

`Index.ets` 只增加入口、返回处理和组件装配。旧 BottomSheet 的模拟录音与固定文字分支已删除。另修正 IconButton 的 label/isEnabled 为响应式属性，否则启动时禁用的麦克风可能无法随存储就绪状态恢复。

## 验证与限制

- 完整 Node 回归 **485/485 通过**，其中语音测试 **28 项**。
- 覆盖：权限拒绝、等待授权时取消、系统失败不上传、迟到识别结果、重复结束、取消请求、录音体积上限、640 字节分帧、WAV/multipart 二进制、中文模型名、服务错误脱敏、草稿保留和超长阻止、配置持久化与写入/校验/凭证失败。
- 本地回环 HTTP 测试验证真实 multipart 请求和 JSON 应答；该测试把原生 HTTP API 适配为 Node fetch，未验证真实云端的识别准确率或额度。
- Android 全 ABI 调试 APK、HarmonyOS 调试 HAP 构建成功；HAP 未配置真机签名。
- 两端专用模拟器已安装构建产物，`scripts/speech-ui-smoke.ps1` 各 **13 项检查通过**：麦克风启动后启用、两种模式、空结果阻止填入、私有配置初始化、空配置拒绝保存、语音页与设置页双向返回、未配置云端时阻止录音、取消后恢复选择。不采集环境音频，不访问外部服务。
- 鸿蒙模拟器已使用当前聊天密钥通过千问实际转写合成普通话音频。两端模拟器均验证了默认配置继承，Android 的真实云端转写和两端真机识别仍待验收。
- 本次为短句转文字输入，不包含语音合成、后台持续聆听或实时语音对话。iOS 未接入。

日志/截图保存在忽略上传的 `.local/speech-*`。`scripts/test-speech.mjs`、`test-speech-storage.mjs`、`test-speech-native-adapters.mjs` 为可复现测试入口。原有 Agent 测试依赖按 `tools/agent-runtime/package-lock.json` 补装，未更改锁定版本；其 node_modules 加入忽略清单。

## 真机验收

分别在两端用同一句普通话测试：主动开始→中间文字→结束→最终文字→编辑→填入→发送；确认已有草稿保留。再测拒绝权限、无声、取消、后台、连续录音、断网和云端鉴权失败。系统路径故意失败时，检查没有发往自定义云端的请求。

通用云端转写需要服务支持 WAV multipart。千问兼容接口使用 JSON 发送音频。需要单独密钥时，请在应用的密码输入框填写。

参考：[Android SpeechRecognizer](https://developer.android.com/reference/android/speech/SpeechRecognizer)、[华为语音识别指南](https://developer.huawei.com/consumer/cn/doc/HarmonyOS-Guides/speechrecognizer-guide/)、[ArkUI-X 平台差异化](https://github.com/arkui-x/docs/blob/master/zh-cn/application-dev/quick-start/platform-different-introduction.md)。
