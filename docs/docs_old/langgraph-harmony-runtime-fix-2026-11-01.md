# 鸿蒙学伴每次请求都报任务失败：定位及修复

## 原因与证据

用户报告所有问题均显示“任务执行失败，请重试”，会话记录随后显示“此次请求未成功，可重新提问”。后一句是失败消息的原有界面状态，并非第二种根因。

本轮在真实鸿蒙模拟器 `127.0.0.1:5555` 复现，使用固定匿名输入和假模型，无真实API请求、无私有密钥读取：

- 修复前设备测试1项失败，图状态error、modelCalls=0、toolCalls=0。
- 原生集合最小探测：数组/展开结果为 `[["__start__","model"]]`，但 `Array.from(new Set([...edges,...waiting]))` 为 `["model"]`。
- LangGraph builder原始边为 `[["__start__","model"]]`，allEdges错误变成 `["model"]`，validate因此判定存在未知起点。失败发生在图构造/校验阶段，尚未调用模型，与该次API认证或超时无关。

## 修复

新增 `tools/agent-runtime/src/native-collections.mjs`，使用原生空Set构造，再通过add逐项填入。esbuild仅向生成的框架运行包注入该构造器，不改变App全局Set、不修改上游依赖、不移除LangGraph、不改URL或密钥。

图的构造和执行统一进入错误处理；失败日志仅输出阶段、固定异常类别、已知API名及函数/行号，不输出异常原文、对话、工具结果或密钥。

## 验证

- 修复后实际鸿蒙设备测试 **3项通过，0失败、0错误**：普通图到达假模型；两个工具连续三轮模型闭环；正式AIConversation → LangGraph → 原OpenAIChatService链路。
- **373项相关电脑端测试通过**，包括生成运行包在故意损坏的原生Set构造器下仍可执行，并确认全局Set未被替换；日志不回显异常中的私有内容。
- 鸿蒙主包/测试包编译通过。通过 `hdc install -r` 覆盖更新测试模块及主包，没有卸载、清空数据或读取密钥；已正常启动EntryAbility。
- 证据：`.local/langgraph-goal2/native-graph-red.log`、`native-graph-collections.log`、`native-graph-set-fix-test.log`、`native-compat-final-test.log`、`compat-final-regression.log`、`compat-final-hap-build.log`。
- 以上假模型结果不代表真实API连接已成功。实际对话仍由用户点击发送，之前模型列表网络超时/401作为独立问题保留。
- 主App更新后，用户已亲自发送普通问题并明确反馈“已正常回答”：鸿蒙真实API普通问答恢复。该反馈未覆盖真实双工具组合或模型列表重新发现，不扩写为全部目标验收通过。
- Android x86_64 APK已同步完整重建成功，并检查所需原生组件；本轮未在Android设备运行。独立审查未发现本次修复的重要问题。

## 下一次人工测试

模拟器中的主App已覆盖更新并启动，普通问题已由用户确认可以正常回答，无需再运行设备测试或卸载。接下来可测试“明天有什么课，还有哪些未完成作业？”。若出现新的HTTP/网络提示，按该提示继续定位真实连接。
