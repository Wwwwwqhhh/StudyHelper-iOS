# 鸿蒙认证头本地验证

目的：确认生产代码 `NativeAIHttpTransport` 通过鸿蒙原生网络层发送的认证头，到达接收端后是否与测试输入完全相同。使用固定公开假密钥，不读真实密钥、配置或聊天数据。

## 运行

当前会话已启动本地服务，并为模拟器 `127.0.0.1:5555` 建立端口转发。打开 `entry/src/ohosTest/ets/test/NativeAIHttp.test.ets`，在 `describe('NativeAIHttpHeaderTest', ...)` 或 `it(...)` 所在行左侧点击测试运行图标，选择运行及该鸿蒙模拟器。`List.test.ets` 只是注册文件，应从包含 describe/it 的实际测试文件启动。查看 `NativeAIHttpHeaderTest.sends_exact_bearer_header_to_local_receiver` 的结果。设备测试包需要使用 DevEco 当前调试签名运行。

如果电脑服务已停止或模拟器重启，在项目根目录重新执行：

```powershell
& 'D:/deveco_studio/DevEco Studio/tools/node/node.exe' scripts/native-ai-header-probe.mjs
```

保留该终端，再在另一终端执行：

```powershell
& 'D:/deveco_studio/DevEco Studio/sdk/default/openharmony/toolchains/hdc.exe' -t 127.0.0.1:5555 rport tcp:18765 tcp:18765
```

## 判读

- 测试通过：接收端收到单个 Authorization 头，值与 `Bearer ` 加固定假密钥逐字一致，且方法和路径正确。接下来检查真实界面输入链路和远端网关处理。
- 收到 422：到达接收端的方法、路径或认证头不符合预期，继续定位原生传输。
- 网络异常：先确认本地服务和端口转发；这不是认证头损坏的证据。

此测试使用本地 HTTP，能够检查原生请求序列化与头传递，不能单独证明远端 HTTPS、代理或重定向行为正确，也不能证明真实输入经过 UI 后与用户原始输入相同。

## 已完成验证

- 本地接收器自动测试通过：拒绝缺少/改变的认证头，接受完整测试标记。
- 生产原生传输参数测试通过。
- 鸿蒙主包和设备测试包 assembleHap 编译通过。
- 21:12 用户通过 DevEco 运行设备测试，模拟器日志确认 `NativeAIHttpHeaderTest.sends_exact_bearer_header_to_local_receiver` 通过，接收端返回 HTTP200，耗时679ms；`Tests run: 1, Failure: 0, Error: 0, Pass: 1`。证据保存在 `.local/model-list-investigation/native-header-device-pass.log`。这证明测试条件下原生认证头传递完整，不代表真实界面输入或远端HTTPS已验证。
- 用户提供的 DevEco 日志包含 `hdc uninstall com.hdukk.studyhelper`，然后安装主包与测试包；原App私有数据可能已经被清除。后续正常启动前需确认连接设置状态；不应再次卸载或清空数据。
- 项目 `List.test.ets` 现已注册此网络集成测试，运行整组 ohosTest 前需要启动接收服务。

完成后可停止本地服务，并删除本次转发：

```powershell
& 'D:/deveco_studio/DevEco Studio/sdk/default/openharmony/toolchains/hdc.exe' -t 127.0.0.1:5555 fport rm tcp:18765 tcp:18765
```
