# Paraformer 本地语音识别（2026-11-19）

## 使用方式

默认本地语音识别改用 Paraformer-zh-streaming 的 sherpa-onnx 兼容 INT8 转换版。应用集成推理运行库，模型权重由用户在首次使用前下载，约 237.2 MB；不会把模型打进 APK/HAP，也不要求安装 FunASR 或其他语音应用。原有云端转写接口、模型和密钥复用规则保留，用户仍在右上角语音设置选择方式，不会自动切换云端。

模型缺失时，点击学伴麦克风后直接在输入区显示下载入口；语音设置也提供同一个模型管理卡片。下载进度、取消和失败信息在页面内显示，没有新增下载弹窗。用户主动点击下载才发起网络请求。下载完成后再次点麦克风开始录音，第二次点击停止，单次上限 30 秒，结果自动追加到可编辑草稿，手动发送。

旧设置中保存的 `system` 值沿用为“本地识别”，已选择 `cloud` 的用户继续使用云端识别。Android SpeechRecognizer、Harmony CoreSpeechKit 的旧适配器已移除。原有热词用于识别后的本地候选替换，当前 Paraformer 路径不向引擎注入热词，也不会向云端发送课程名称。

录音过程中，输入区显示累计识别文字，后续修正替换此前快照，不重复拼接到草稿。预览可滚动、复制，默认跟随最新文字；手动查看前文后可点“查看最新”恢复跟随。取消清除预览，识别中断时保留已有预览供核对。

选择云端且本地模型已下载时，同一份录音也交给本地引擎产生实时预览，停止后只上传一次完整录音，最终仅把云端结果追加到草稿。界面标注本地预览与云端最终结果的区别。本地预览不可用时仍保留云端录音与转写；未下载本地模型时显示停止后返回文字的页内说明。

## 下载和生命周期

- 模型固定到发布仓库的 `8e40c43` 修订，下载 `encoder.int8.onnx`、`decoder.int8.onnx` 和 `tokens.txt`。文件长度与 SHA-256 均通过校验后，才生成校验标记并允许启用。
- 网络流直接写入应用私有目录的 `.part` 文件，不把整个模型保存在 JS 内存中。连接超时 20 秒，60 秒无数据进展则停止；有持续进度的大文件下载不受单次 60 秒总时长限制。
- 下载可取消，重试复用已经完整校验的文件；未完成文件重新下载。应用中断留下的文件不具备校验标记，不能被当成可用模型。下载源需要设备网络能够访问 Hugging Face。
- 录音使用 16 kHz、单声道、16 位 PCM。共享适配器按 200 ms 合并数据，串行交给原生工作线程解码，停止时提交尾部音频和静音填充，再获取最终文字。
- 取消、页面销毁和后台切换沿用现有取消机制。迟到的模型加载和解码结果不会进入草稿，原生会话随后释放。处理队列限制积压音频，避免无限增长。

## 开发构建

在项目根目录执行：

```powershell
. ./.local/enter-studyhelper-env.ps1
./scripts/prepare-local-speech-runtime.ps1
ace build apk --debug --target-platform 'arm64,arm,x86_64'
ace build hap --debug
```

准备脚本下载并校验固定版本 sherpa-onnx v1.12.17 的运行库。Android 支持 arm64-v8a、armeabi-v7a、x86_64；Harmony 构建 arm64-v8a、x86_64。第三方运行库缓存于被忽略的 `.local/`，构建所需的 `entry/libs/` 和 Android `app/libs/` 不上传 Git。Android Gradle 在 ACE 收集完成后再次复制 JNI/ONNX 库，并检查所打包架构的原生依赖，避免 ACE 清理导致缺库。

主要入口为 `LocalSpeechModelStore.ets`（下载和校验）、`LocalSpeechSession.js`（共享流式处理）、Android `LocalSpeechBridge.java`（Java/JNI 工作线程）、Harmony `local_speech.cpp`（C API/NAPI 异步任务）。`SpeechSession.ets` 继续负责录音权限、录音时限、取消和云端转写。

Android 原生适配器将 ArkUI-X 的虚拟 filesDir 映射到 Activity 私有目录中的 `files/`，避免 Java 直接使用虚拟路径而无法加载已下载的模型。传入的目录名限定在 Paraformer 模型目录内，并在解析后检查路径仍位于应用私有目录。

## 验证范围

本轮完整 Node 回归 516 项全部通过，Android 三个 ABI 的调试构建和 Harmony arm64/x86_64 调试构建均成功。检查最终 APK/HAP，所需推理库完整，未包含 `.onnx` 权重或模型词表。

自动化入口为 `scripts/test-local-speech.mjs`、`scripts/test-speech-native-adapters.mjs` 和原有语音会话/配置测试。覆盖模型完整性、下载失败与取消、音频顺序、尾帧、迟到结果、队列上限和云端实际 HTTP 协议。原生公开样例测试使用隔离的本地测试工程和专用模拟器，结束后重新安装正式工程构建；测试样例和模型仅在 `.local/`，未进入应用资源。

两端专用模拟器均验证了缺失模型时的页面内提示、下载入口与本地/云端模式；隔离工程通过本机测试服务器下载真实权重，校验 SHA-256 后调用实际原生引擎。两端均返回 50 次中间结果，最终文字均为“昨天是 monday today day is 礼拜二 the day after tomorrow 是星期三”。这验证的是公开中英混合样例的流式解码路径，不是大学学习热词或噪声识别率对比。Android 同时验证了超过 60 秒的大文件流式下载。

真机麦克风、不同设备性能及嘈杂普通话准确率仍需要实际设备验证；公开样例解码不能替代这些结果。

## 2026-11-24 启动优化

模型与录音流分开管理。Android 工作线程和 Harmony NAPI 各缓存一个当前目录的识别器，每次录音创建独立音频流。结束或取消后释放音频流，模型保留到离开学伴、打开设置或应用退后台。仍在解码的会话保留模型引用，结束后才销毁，避免释放后继续访问。

学伴页面可见、默认使用本地识别且模型已下载时异步预加载，预加载不申请麦克风权限、不录音。页面隐藏后取消待启动的准备工作并释放缓存，返回时重新准备。前台模型缓存会增加内存占用。首次加载模型仍需等待，界面明确显示“正在加载语音模型”。

本机鸿蒙模拟器使用真实已下载模型复测，原版两次从点击到检测到“录音中”分别约 11.6 秒和 3.4 秒。优化版在预加载完成后，两次分别约 2.3 秒和 2.2 秒，包含自动化点击、等待和界面检测开销。该轮预加载约 5.9 秒，两次原生会话打开均为 1 毫秒，原生日志确认复用了模型。数据仅反映该模拟器，真机耗时需另测。本机日志为 `.local/speech-startup-baseline.txt` 与 `.local/speech-startup-final.txt`。

参考：[sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx)、[流式 Paraformer 模型说明](https://k2-fsa.github.io/sherpa/onnx/pretrained_models/online-paraformer/paraformer-models.html)、[模型发布仓库](https://huggingface.co/csukuangfj/sherpa-onnx-streaming-paraformer-bilingual-zh-en)。
