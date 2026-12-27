# 网关基础地址兼容验证

用户反馈 Tokendance 的 `https://tokendance.space/gateway` 无法检索模型。官方接入说明使用 `https://tokendance.space/gateway/v1`：https://tokendance.space/docs/alice 。实际无凭证 GET 验证，`/gateway/models` 返回 404，`/gateway/v1/models` 返回 200 和标准 `data[].id`，本次共 108 个模型。

修复 `AIConnectionService.ets`：先请求输入基础地址的 `/models`；仅在 404/405 且地址不以 API 版本段结尾时，再尝试同一地址下的 `/v1/models`。认证、限流、服务端或网络失败不触发此尝试。成功后分别记录用户输入地址与解析出的实际地址，选择校验使用原输入，生成配置使用实际地址，避免检索成功但选择失败或聊天仍用错误路径。不绑定供应商域名。

- 新增缺少 `/v1` 的回归测试，修复前失败，修复后通过；覆盖实际地址保存、已有版本不重复追加、认证不重试以及取消隔离。全套 107 项测试通过。
- 以实际生产 ArkTS 检索/选择代码和 Node 网络适配器请求 Tokendance，确认 404 → 200、108 个模型、保存基础地址 `/gateway/v1`。仅使用明确的测试占位密钥，不使用任何用户真实凭证；没有发送聊天请求。模型列表公开可读，不代表实际聊天权限和额度已验证。
- Android 完整构建成功，APK 原生组件校验通过。安装时未找到设备，用户需要重新连接设备/启动模拟器后安装新版；没有覆盖用户设备设置。
- 鸿蒙 `assembleHap --parallel --incremental --daemon` 编译成功，退出码 0；本轮未安装或运行鸿蒙端。

日志位于本机忽略目录 `.superpowers/sdd/2026-10-10-gateway-route/`。源码修改未提交、未推送。
