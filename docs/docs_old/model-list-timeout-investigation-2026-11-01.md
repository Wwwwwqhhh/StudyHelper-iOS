# 鸿蒙模型列表超时排查

2026-11-01。服务地址由用户提供：`https://maas.qianwenaiapi.com/compatible-mode/v1`。用户确认地址/密钥无误；没有读取、打印或导出密钥。

## 已确认的事实

- 初始鸿蒙设备 `127.0.0.1:5555` 的 App 进程日志两次报告 `AI HTTP transport failed, code=2300028`，当时是原生请求超时，不是已收到列表后 JSON 解析失败。后续状态见下方认证排查。
- 电脑使用不带认证的模型列表请求收到 HTTP 401；显式禁用代理的电脑请求也收到 401。
- 设备 DNS 和 Ping 正常。设备 OpenSSL 请求在两个 IPv4 地址、TLS1.2/TLS1.3 组合下均收到 401；后续按域名默认访问也收到 401。最初单次按域名超时没有稳定复现，不能据此认定 IPv6 或 TLS 版本是根因。
- 服务支持并协商 HTTP/2；电脑 HTTP/2 请求也收到 401。设备 OpenSSL 的 HTTP/1.1 探测成功不等于 App 原生 HTTP/2 请求成功。
- OpenSSL 命令行的 CA 提示与 App 信任库不同，不能把其提示直接认定为 App 证书故障。没有修改 App 证书校验。

## 本轮改动

1. `AIConnectionService.ets` 区分超时、DNS、连接、证书/TLS错误与无效 JSON；展示原生错误码，不回显响应正文、原始异常或密钥。取消后的旧请求仍不更新列表。
2. `AIHttpTransport.ets` 仅将现有模型列表 GET 的 usingProtocol 固定为 HTTP1_1，作为协议协商差异的最小兼容性试验。POST 的聊天/课表识别协议、代理、证书策略、URL 和密钥处理不变；没有新增自动重试。

第 2 项不是已经证实的 HTTP/2 根因修复。需要重新安装含此改动的鸿蒙包，实际获取列表后判断；失败应按新提示和日志继续调查，不能只延长超时或关闭证书验证。

## 检查与后续

- 补充模型列表错误分类和原生请求参数回归测试，先确认失败再实现。
- 本轮 152 项自动测试通过；鸿蒙 assembleHap 编译通过，项目未配置签名，未在设备安装本次新包。
- 证据保存在 `.local/model-list-investigation/`：harmony-app.log / harmony-retry.log、未认证网络探测日志、final-tests.log、final-hap-build.log。
- 用户使用自己的 DevEco Debug 签名重新构建、覆盖安装，保留现有连接与数据，再点击获取模型列表。若仍超时，反馈新提示/错误码，不需提供密钥。

目标 1 保持“实现就绪、真实原生/API 人工验收中”，目标 2 未开始。

## 后续：已响应，但返回 HTTP 401

- 用户更新后反馈认证失败；新进程 9454 在 20:49:28 记录 `AI HTTP response: status=401, type=string`。当前阻塞已从超时变为认证拒绝，但不能据此断定用户密钥无效。
- 源码核对：输入和存储传递密钥，模型列表使用 `Authorization: Bearer <key>`。自动测试验证发送给原生 HTTP 边界的认证头；这不能证明远端实际收到了该头。
- 电脑不带密钥的 `/models` 响应明确要求 Bearer 认证，与现有写法一致。没有使用用户密钥测试，也没有确认其列表权限与聊天权限是否相同。
- 将原来的 401/403 合并提示改为包含状态码的固定分类：服务报告未收到密钥、服务不接受密钥、服务拒绝接口权限、原因尚不明确。只解析已知语义，不输出服务原始正文或任意 error.code，避免部分服务把密钥回显到日志。
- 新增 5 项分类及不泄露正文的回归测试，确认旧代码失败后修改；当前 157 项测试通过，鸿蒙 assembleHap 编译成功（未签名、未安装）。日志：`auth-tests.log`；编译结果：`auth-hap-build.log`。
- 需要用户更新签名包后点击列表，依据新提示进一步定位；同时等待可用客户端名称、该客户端是否支持获取列表的信息。不增加猜测性的备用地址、认证方式或绕过列表流程。

## 21:12 原生认证头测试通过

用户已确认不需要再核实可用客户端，后续按URL与密钥正确的前提排查App。已在实际鸿蒙模拟器执行生产 NativeAIHttpTransport 的本地回环测试：1项通过、0失败、0错误，固定假密钥在接收端逐字一致。详见 `native-ai-header-probe-2026-11-01.md`。这排除了该本地条件下原生网络层普遍丢失/截断/重复认证头的假设，不能推导真实输入或远端HTTPS请求已正确。

DevEco测试启动日志含卸载主App操作，可能清除了原连接设置。后续恢复正常App运行，先确认连接状态再复现实际模型列表请求，不再次运行会卸载数据的测试流程。

## 21:18 后续：再次超时，抓到 TCP SYN_SENT

- 正常App进程4713在21:18:19报告2300028。源码仍保留模型GET的HTTP1_1设置，不能认为之前的协议兼容试验已经修复网络。
- 同期电脑不带认证直连目标接口约374ms收到401；设备DNS、Ping正常。设备不带认证的OpenSSL探测有时完成TLS/返回401，有时在连接阶段超时；其他站点也有探测超时，因此不能从Ping成功推断HTTPS稳定。
- 在一次20秒匿名探测仍等待期间，宿主Emulator.exe进程59496到101.201.58.201:443的TCP连接状态为3（SynSent），设备/proc/net/tcp同目标状态为02（SYN_SENT），有重传。该探测没有建立TCP连接、未进入TLS/认证。说明存在独立于真实密钥和App配置的模拟器外网TCP连通性问题；尚未定位到具体防火墙、NAT、VPN或服务端网络策略，不应凭此关闭它们。
- 临时加密字节转发只用于匿名连通性对照，不读取用户密钥、不修改App连接、不解密TLS，60秒后自动退出；对应临时18443端口转发在完成后清理。此对照与直连均曾完成TLS握手，不能据此认定必须走代理。
- 下一步先冷启动模拟器（保留磁盘数据，不执行Wipe Data、卸载或清空配置），恢复正常App后复测网络。网络稳定后，再单独确认401原因。没有延长超时、自动重试、硬编码服务IP、关闭证书校验或变更密钥。

## 对照已有实现并撤回协议试验

用户要求参考原有代码后，对比HEAD `fcf42b9` 与历史提交 `d6b941c`、`79729ab`、`5a4dbe9`：

- 模型列表原本就由AIConnectionService通过NativeAIHttpTransport发送GET；学伴原本就通过OpenAIChatService和同一原生传输类发送POST。LangGraph的AgentModelBridge仅委托既有OpenAIChatService，不参与获取模型列表。
- AISettingsActions、AIKeySheet、OpenAIChatService、AIConfigService、AICredentialStore均与HEAD无差异。模型获取的路径拼接、密钥传递、请求超时参数未因框架接入而更换；AIConnectionService的工作区变更是错误提示和解析错误分类。
- AIHttpTransport唯一工作区差异是排查中新增的GET强制HTTP1_1。它未解决反复超时，也没有证实是所需兼容处理，现已撤回。`git diff --exit-code HEAD -- entry/src/main/ets/services/AIHttpTransport.ets`通过，网络发送文件已恢复到原版本。
- 更新参数回归测试先确认失败，再撤回试验；158项测试通过。此恢复不代表真实接口已经修复，也不能抹去此前捕捉到的SYN_SENT网络证据。
- 验证日志：`original-transport-tests.log`、`original-transport-build.log`。后续人工验证只运行正常entry配置，避免再执行会卸载主App的设备测试。
