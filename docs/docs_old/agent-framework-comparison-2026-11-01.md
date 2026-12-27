# Vercel AI SDK 与 LangGraph.js 原生适配对照

日期：2026-11-01，基线 fcf42b93cb9a01f083205ef2de536c190f9bf0ef。承接同日 OpenAI Agents SDK 适配试验。

## 验收条件与实测结论

在现有 ArkUI-X App 的原生 Ark 运行时，从 ArkTS 入口加载随包 JS（编译为 ABC），顺序调用匿名 query_schedule / query_homework 两个 ArkTS 回调。不得使用 WebView 或独立服务，不调用真实模型 API，不读取凭证或个人业务数据。两个候选均在 Android x86_64 模拟器完成最小闭环。

| 框架 | 固定版本 | 编排方式 | 实测结果 |
| --- | --- | --- | --- |
| OpenAI Agents SDK | @openai/agents-core 0.21.0 | Runner + 官方 ScriptedModel | 上轮通过 |
| Vercel AI SDK | ai 7.0.159 | ToolLoopAgent + 官方 MockLanguageModelV4 | 本轮通过 |
| LangGraph.js | @langchain/langgraph 1.6.0 | Web 入口 StateGraph + 自定义假模型节点、工具节点和条件边 | 本轮通过 |

LangGraph 验证的是低层状态图的编排能力，不是预置 ReAct Agent 或真实模型适配器。三者行为验收条件一致，测试实现及抽象层次不相同，不据此排名功能完整度。

两个候选都断言：工具按顺序各执行一次、模型三轮、第二轮有课表结果、第三轮同时有课表/作业结果、最终输出 combined-plan。回调由 ArkTS 入口返回 math-course / algebra-task。它们是匿名模拟业务工具，未接入数据库。

最终从 App 私有目录读取的结果（comparison5/result.json）：

```json
[
  {"name":"ai","status":"pass","result":{"status":"pass","tools":["query_schedule","query_homework"],"modelCalls":3,"finalOutput":"combined-plan","feedbackVerified":true}},
  {"name":"langgraph","status":"pass","result":{"status":"pass","tools":["query_schedule","query_homework"],"modelCalls":3,"finalOutput":"combined-plan","feedbackVerified":true}}
]
```

## 实际适配

沿用上轮的系统 TextEncoder、对象克隆、事件、取消接口适配。本轮共同使用同一套适配层，未分别裁剪到各框架最小依赖，因此不能把适配层全部内容都算成某一个框架的必要成本。

- TextDecoder / URL / URLSearchParams：映射到 @ohos.util / @ohos.url 的系统实现。
- Web Streams：web-streams-polyfill 4.2.0，提供 ReadableStream / WritableStream / TransformStream。
- Headers：headers-polyfill 4.0.3。Vercel 执行 agentHeaders 时实际发现此缺口。
- LangGraph 创建检查点 UUID 时使用 crypto.getRandomValues：通过 @ohos.security.cryptoFramework.createRandom().generateRandomSync 提供系统随机字节；randomUUID 使用 util.generateRandomUUID。测试实际使用 Uint8Array；不是完整 WebCrypto 实现。
- queueMicrotask：Promise 微任务调度，回调异常通过定时任务抛出。LangGraph 的内部调度路径实际用到此接口。
- AbortSignal.throwIfAborted：未取消时返回，已取消时抛出 reason 或 AbortError。启动前另检查了未取消/已取消两种状态，防止使用空实现绕过检查。这不等于完整工作流取消/原因传播验收。

没有修改 node_modules 中的 SDK 源码，没有伪造网络响应来声称真实 API 成功，也没有绕过工具回传断言。

### 编译适配

使用 esbuild 0.28.2，browser 条件导出，ESM，target ES2015，以处理第一轮试验遇到的 es2abc 语法问题。

ES2015 生成的异步辅助代码在此环境下需要把 `generator.apply(__this, __arguments)` 规范化为 `generator.apply(__this, __arguments || [])`。原始生成代码传 null 参数列表，替换为空数组保持此次调用的无参数语义；修改对象是打包器生成的辅助函数，不是框架业务源码。ai、langgraph 两个 bundle 各有两处匹配。它是需要维护的构建适配，不能表述为纯粹安装依赖即用。

曾尝试让 esbuild 单独降低 object-extensions，但工具不支持该转换，随即采用上述路径；未用无法编译的输出作为运行证据。

## 迭代记录与材料

材料位于 Git 忽略目录 `.local/agent-adaptation-probe/`：

- comparison1：两个框架都在加载时缺 URL。
- comparison2：补系统 URL 后，Vercel 缺 Headers；LangGraph 缺 crypto / queueMicrotask，任务未完成，没有通过结果。
- comparison3：补接口后，测试记录器多余的外层 finally 引用了作用域外 timeout，结果未落盘；不作为通过证据。
- comparison4：修复记录器后，Vercel 通过；LangGraph 缺 throwIfAborted。
- comparison5：补实际取消检查后，两者均通过。build.log、runtime.log、result.json 为最终构建、设备日志和原生结果。
- comparison-source/、EntryAbility.comparison.ets：最后一次实际使用的测试代码。
- comparison-restored-build.log：撤回临时入口后的原工程构建。

Android AVD 为 StudyHelper_CourseAgent_20261026，emulator-5554，延续此前冷启动会话；每轮构建成功后才 install -r。未清除数据，未改模型配置。原始运行日志含框架捕获的可选代码生成失败信息（如禁止 new Function），不能把一条被捕获日志单独解释成最终失败；以最终断言结果为准。

可复用源保存在 scripts/fixtures/agent-framework-adaptation/：ai-composite.mjs、langgraph-composite.mjs、comparison-adapter.mjs、comparison-gateway.js，依赖同目录 native-adapter.mjs。锁定的完整依赖在 `.local/agent-framework-probe/package-lock.json`。

复现时使用上述三个 bundle 构建设置，把 adapter/ai/langgraph 输出放入临时原生源码目录 frameworkprobe，并提供 gateway.d.ts 声明及 EntryAbility.comparison.ets 中的入口调用。完整构建及安装方法见 `.local/agent-adaptation-probe/run.ps1`。不要把打包器条件 browser 误解为执行时使用浏览器。

## 结论的适用范围

三个候选都有在当前 Android 原生环境执行最小组合任务的证据，不能再以 ArkTS 原生接入必然不可行作为自建理由，也不能只凭 OpenAI 先通过便认定它更优。

尚未比较真实“学伴”API 接入、实际业务工具、模型正确性、鸿蒙运行、iOS、生产包体/内存/启动耗时、RAG、持久化恢复、完整取消与超时语义。测试 bundle 含假模型和不同抽象层的代码，不能用其文件大小直接给生产框架轻量化排名。

本轮业务入口已恢复，临时 frameworkprobe 移到 .local；适配源码仅作为测试资料保留，没有自动接入学伴。模拟器已安装的测试包已停止，正常使用前需安装业务包。
