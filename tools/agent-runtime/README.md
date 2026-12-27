# StudyHelper 原生 Agent 运行包

此目录只在开发时使用 Node/npm。App 随包加载已生成的 JS，编译为 ABC，运行时不启动 Node、WebView 或服务。

在工程根目录执行：

```powershell
& 'D:/deveco_studio/DevEco Studio/tools/node/node.exe' 'D:/deveco_studio/DevEco Studio/tools/node/node_modules/npm/bin/npm-cli.js' ci --prefix tools/agent-runtime --ignore-scripts
& 'D:/deveco_studio/DevEco Studio/tools/node/node.exe' scripts/build-agent-runtime.mjs
& 'D:/deveco_studio/DevEco Studio/tools/node/node.exe' scripts/build-agent-runtime.mjs --check
& 'D:/deveco_studio/DevEco Studio/tools/node/node.exe' --test scripts/test-agent-runtime-build.mjs scripts/test-agent-runtime-compat.mjs scripts/test-study-agent.mjs scripts/test-agent-native-boundary.mjs
```

生成的 `entry/src/main/ets/agent/generated/` 与 `rawfile/agent-runtime-licenses.txt` 和源/锁文件一同纳入版本控制。修改源后先生成，再执行测试；`--check` 不修改文件，过期产物会失败。默认 App 构建直接使用生成文件。

`graph.mjs` 编排学伴，`course-graph.mjs` 编排网页识别；两者通过 ArkTS 注入的 complete/execute/isCancelled 调用现有网络和工具。网页图有独立的 32 次模型预算及模型／工具节点，读取和校验复用从原循环提取的 `CourseRecognitionTools`，正式路径不回退旧循环。`runtime-adapter.mjs` 提供实际所需标准接口；`NativeAgentEnvironment.js` 使用系统 URL、编码和随机数实现并延迟加载图。兼容代码不是完整浏览器或 WebCrypto 实现，不支持的 API 不应伪造成成功。

构建使用 browser 条件导出以避开 Node 依赖，实际执行在原生 Ark 运行时。ES2015 生成的异步辅助函数须把 null 参数列表规范化为空数组；锁定版本下图包匹配两处，变化时构建失败并要求重新检查。未编辑上游框架源。

鸿蒙模拟器实测发现原生 `new Set(iterable)` 会破坏连线元组：输入 `[["__start__","model"]]` 时，输出集合变成 `["model"]`，导致图初始化失败且模型调用次数为0。`native-collections.mjs` 通过空集合构造后逐项add保留输入；构建时仅注入LangGraph运行包，不替换App的全局Set。`NativeStudyAgent.test.ets` 覆盖普通图、双工具三轮闭环和正式AIConversation链路；已记录修复前失败、修复后3项通过。电脑端另对生成包模拟损坏的原生构造器，防止只测未打包源码而漏掉原生差异。

“设置 → 连接与工具测试”仅由用户点击触发匿名真实 API 测试。正式学伴复用原模型服务，注册真实课表/作业查询及导入确认卡片。明确导入意图初次只回文字时，额外允许一次指定工具请求，单独记录 entryModelCalls，不占原 8 次普通模型调用预算。

`CourseImportTaskService` 在同一进程管理上传、补周次及最终保存的受控等待，以原 actionId（手动入口以 commitId）作为 taskId，并绑定 runId、配置版本、快照及候选版本。识别图取得候选后到达 END，后续继续本地任务，不为了保存回执再请求模型；这不是启用了 LangGraph checkpointer 或 Command(resume)。补周次推进候选版本，保存前重新核对来源并校验确认摘要，仓库事务完成后用真实 import receipt 将所属任务和原卡片同步为已保存。进程被杀不自动续跑，原数据库的 interrupted 和幂等规则继续生效。退出诊断仅取消该诊断实例。

生成物通过 `.gitattributes` 约定 LF，检查仍逐字比较四个 JS/声明文件及许可证；写入使用临时文件替换，避免全量测试并发读取半个生成包。详见 [本轮实施与验证](../../docs/docs_old/langgraph-course-implementation-2026-11-03.md)。

第三方许可证来源：上游 npm 包内 LICENSE；缺少单独许可证文件的两个包，分别保留 cfworker 与 tiktoken 上游仓库根许可证，见 licenses/ 及工程 THIRD_PARTY_NOTICES.md。
