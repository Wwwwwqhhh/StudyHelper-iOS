# 第三方 Agent 框架原生运行最小试验

日期：2026-11-01（Asia/Shanghai）。基线 HEAD：fcf42b93cb9a01f083205ef2de536c190f9bf0ef。

## 测试目标与边界

在现有 StudyHelper 的 ArkTS 入口调用第三方包，随 App 编译成 Ark 字节码，不使用 WebView、不增加服务。此处测试的是 ArkTS 调用打包后的 JavaScript 模块，不是将框架源码改写成严格 ArkTS。

不调用真实模型 API，不读取模型凭证，不查询或修改个人课表/作业。仅在 Android 模拟器运行；鸿蒙只验证当前工程的 HAP 编译，未安装运行；iOS 未验证。

## 固定版本与样例

| 包 | 版本 | 最小入口 |
| --- | --- | --- |
| @openai/agents-core | 0.21.0 | Agent + Runner + ScriptedModel，一次 query_schedule 工具调用、两次假模型响应 |
| ai | 7.0.159 | 导入 ToolLoopAgent 并检查导出类型，未执行工具循环 |
| @langchain/langgraph | 1.6.0 | Web 入口 StateGraph，执行单节点并返回 native-tool-ok，未连接真实模型 |
| esbuild | 0.28.2 | 浏览器条件导出、ESM、target es2015 |

样例是临时兼容性探针，不代表业务工具已经接入。浏览器条件用于选择无 Node 依赖的实现；执行地点仍是 App 原生 Ark 运行时。

## 实际结果

1. 原工程 assembleHap 对照构建成功。
2. 不选择浏览器条件的 neutral 打包遇到 Node 内置模块依赖，不能直接将其当作 ArkTS 运行环境。
3. 浏览器条件 + ES2020 打包成功，但 AI SDK 和 LangGraph 的部分语法未通过 es2abc。
4. 改为 ES2015 后，三个包一起通过 assembleHap，也完成 Android x86_64 APK 构建。
5. Android AVD StudyHelper_CourseAgent_20261026 使用 -no-snapshot-load 冷启动，启动完成后通过 adb install -r 安装，没有清空数据。启动测试包后，原生 ArkCompiler 日志记录：

| 框架 | 第一个明确的加载障碍 | 实际位置 |
| --- | --- | --- |
| OpenAI Agents SDK | ReferenceError: TextEncoder is not defined | frameworkprobe/openai.js |
| Vercel AI SDK | ReferenceError: TransformStream is not defined | frameworkprobe/ai.js |
| LangGraph.js | ReferenceError: TextEncoder is not defined | frameworkprobe/langgraph.js |

三个框架均未完成 Android 端样例执行；错误发生在模块加载阶段。不能把编译通过当成运行通过，也不能把这些首个障碍解释为全部不兼容项。

OpenAI 样例另外在电脑 Node 24.14.1 上运行通过：PASS:tool=1,model=2,output=done。这仅证明样例本身可执行，不是手机成功证据。

Android 首轮增量打包曾因已有网络/存储等原生库漏收集被项目检查拒绝；执行 ACE clean 再完整构建后成功，属于项目已有构建问题，不归因于框架。

## 结论

这三个固定版本的框架经过简单打包处理可以进入当前原生编译链，但未经运行环境适配不能直接加载使用。试验尚未证明它们不可适配，也不足以支持必须自建。后续最小适配应先研究 TextEncoder 和 Web Streams 等标准接口，再继续测模块初始化和工具循环，不能用空壳实现掩盖缺失能力。

## 证据与复现材料

完整材料位于 Git 忽略目录 `.local/agent-framework-probe/`：

- `package-lock.json`：实际依赖版本；`prepare.mjs`：三个样例及打包设置。
- `staged-source/`、`EntryAbility.probe.ets`：原生入口与随包 JS 探针。
- `baseline.log`：基线构建；`native-bundles.log`：初次语法失败；`native-es2015.log`：降低语法版本后的成功构建。
- `android-build.log`、`android-full-build.log`：首次打包失败与完整构建成功。
- `android-runtime.log`、`runtime-summary.log`：Android 原生运行日志及摘录。
- `node-control.log`：电脑样例对照；`restored-build.log`：撤掉探针后的原工程构建。

重新试验时，把 staged-source 复制为 entry/src/main/ets/frameworkprobe，并临时替换 EntryAbility 为 EntryAbility.probe.ets，再按项目 Android 完整构建方式构建；务必保留原入口备份。此次试验结束已将探针移出业务源码，并按字节恢复原 EntryAbility。Android 模拟器仍保留已安装的测试包，应用已停止；以后正常运行应安装业务构建包。
