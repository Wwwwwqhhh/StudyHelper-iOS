# OpenAI Agents SDK 原生适配试验

2026-11-01，基于 fcf42b93cb9a01f083205ef2de536c190f9bf0ef。承接同日最小运行试验。本轮只适配 OpenAI Agents SDK，未对另外两个框架给出新的通过结论。

## 实测结论

OpenAI Agents SDK 0.21.0 在 Android x86_64 模拟器的 ArkUI-X 原生 Ark 运行时完成单工具、双工具闭环。由 ArkTS EntryAbility 进入随包 JS 模块，再回调 ArkTS 函数执行匿名查询。没有使用 WebView、Node 服务或真实模型 API，也没有修改 SDK 源码。

这是 ArkTS 调用编译为 ABC 的 JS 依赖的接入试验，不是 SDK 源码全部通过严格 ArkTS 语法检查的证明。

## 适配内容

- TextEncoder：接入平台 `@ohos.util.TextEncoder`。
- structuredClone：使用 `@ungap/structured-clone` 1.3.1。
- Event / EventTarget / CustomEvent：使用 `event-target-shim` 6.0.2，CustomEvent 补充 detail 属性。
- AbortController / AbortSignal：使用 `abort-controller` 3.0.0 的真实实现入口 `dist/abort-controller.mjs`。包的默认 browser 入口只是导出浏览器已有实现，不适用于此环境。
- SDK 使用浏览器条件导出以避开 Node 内置模块依赖，esbuild 0.28.2 打包目标使用 ES2020，保留原生 async。不是在浏览器中执行。
- 关闭 SDK tracing；使用官方 ScriptedModel 作为确定性假模型。

未证明这些兼容实现覆盖全部标准行为。例如取消原因传播、流式响应、并发隔离均未验收，不能据此宣称 SDK 全功能可用。

## 过程与证据

材料位于 `.local/agent-adaptation-probe/`。

| 轮次 | 结果 |
| --- | --- |
| round1 | 编码器缺口消失，ES2015 异步辅助代码在 generator.apply 处产生 TypeError |
| round2 | 改为 ES2020 后进入工具 schema 处理，遇到 structuredClone 缺失 |
| round3 | 兼容包默认 browser 入口假定存在 self/window，加载 AbortController 失败 |
| round4 | 明确选择真实兼容实现后，单工具闭环通过 |
| round5-composite | 两个 ArkTS 工具回调、三轮模型请求、结果回传检查全部通过 |

单工具结果：`{"status":"pass","result":"PASS:tool=1,model=2,output=done"}`。

双工具最终原生结果：

```json
{"status":"pass","result":{"status":"pass","tools":["query_schedule","query_homework"],"modelCalls":3,"finalOutput":"combined-plan","feedbackVerified":true}}
```

假模型在第二轮检查实际输入是否包含课表工具结果，第三轮检查是否同时包含课表和作业工具结果。工具执行顺序、调用轮数、最终输出和假模型步骤消费均有断言。匿名回调在 ArkTS 入口返回 `math-course` / `algebra-task`，没有访问业务数据库。

`round4/result.json`、`round5-composite/result.json` 是通过 adb run-as 从 App 私有目录读取的结果；各轮 `build.log`、`runtime.log` 保存构建与设备日志。设备为已冷启动的 Android AVD StudyHelper_CourseAgent_20261026（emulator-5554），安装使用 install -r，无清除数据。`composite-node-control.log` 是单独的电脑对照，不代替设备证据。

## 可复用测试源

`scripts/fixtures/agent-framework-adaptation/` 保存以下测试源，不被业务入口引用：

- `native-adapter.mjs`：标准接口适配。
- `native-composite.mjs`：真实 SDK Runner + 两工具与回传断言。
- `gateway.js`：平台编码器注入和延迟加载，捕获错误后返回 JSON。

完整锁文件和现成复现脚本仍在 `.local/agent-framework-probe/package-lock.json`、`.local/agent-adaptation-probe/run.ps1`。复现时，先在前者目录安装对应依赖，把 mjs 测试源复制到该目录以解析依赖；分别打包 adapter 与 composite 为原生源码目录中的 adapter.js / openai.js，使用 ESM、browser 条件、ES2020；gateway 不经浏览器执行。原生入口示例保存在 `.local/agent-adaptation-probe/EntryAbility.adapted.ets`。不要把第三方代码简单改为 .ets 后宣称已完成移植。

## 边界及收尾

这次证明 SDK 可经小范围适配在当前 Android 原生环境完成组合工具执行。尚未接入“学伴”真实 API，尚未接入真实课表/作业工具、RAG、流式输出、取消、超时或后台恢复；鸿蒙及 iOS 没有运行验收。

业务 EntryAbility 已按备份恢复，临时 frameworkprobe 目录移回 `.local/agent-adaptation-probe/adapted-source`，适配未自动启用到“学伴”。恢复后构建记录为 `restored-build.log`。模拟器中的测试包已停止，仍保留该安装版本；正常使用前应重新安装业务构建包。
