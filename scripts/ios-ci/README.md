# 课间学伴 iOS 云端构建

当前工作流只监听 codex/ios-cloud 的指定文件变更。需要重跑同一提交时，在 Actions 的 iOS cloud 运行详情选择 Re-run all jobs。工作流进入默认分支后才能通过 Run workflow 手动调度。默认不启动签名任务，也不发布到 App Store Connect。

## 更新共享代码

云端 macOS 编译 Objective-C、C++、Swift、WidgetKit 扩展及 iPhone 和模拟器两个目标。ArkTS 使用 Windows DevEco Studio 26 生成的 entry 模块快照。云端会比对源码指纹，修改共享源码后必须先在同一提交对应的工作树重新生成快照。不要上传个人配置或整套 SDK。

在项目根目录使用 PowerShell，按安装位置调整工具路径。先暂存需要提交的新源码，使 git ls-files 能列出新文件。确认要打包的文件与即将提交的源码相同。

~~~powershell
node scripts/prepare-ios-assets.mjs "E:/DevEco Studio" "$env:LOCALAPPDATA/ArkUI-X/Sdk/26.0.0/arkui-x"
if ($LASTEXITCODE) { throw 'ArkTS build failed' }
py scripts/ios-ci/snapshot.py .arkui-x/ios/arkui-x/entry
if ($LASTEXITCODE) { throw 'Export failed' }
git add scripts/ios-ci/entry.zip
~~~

sdk.py 通过固定 SHA-256 校验华为 SDK 26.0.0.28，按 apiConfig.json 解析当前应用所需组件及依赖，仅在临时 macOS checkout 中增加框架引用。引入新的跨平台模块时同步检查依赖列表。语音库由 scripts/prepare-ios-speech-runtime.py 准备。

## 结果与边界

- StudyHelper-iOS 构建产物包含适用于模拟器的 app.zip 和未签名的真机 IPA。下载后先解压最外层的 GitHub artifact。未签名 IPA 不能直接安装到手机。
- iOS-report 保存 Xcode 日志、模拟器截图和识别文本。模拟器验收使用全新数据，检查首页、课表 URL、冷启动和重启。空课表无法区分具体周次，该逻辑另有 Node 用例。实际桌面交互、后台刷新、蓝牙、相机和登录仍需设备验证。
- GitHub 默认保留上述产物 7 天。可用 python3 scripts/ios-ci/verify.py 文件路径 校验包内容和 CPU 平台。

## 给已登记的 iPhone 签名

在 Apple Developer 注册设备。为 com.hdukk.studyhelper 与 com.hdukk.studyhelper.ScheduleWidget 分别配置显式 App ID 和同一个 group.com.hdukk.studyhelper。用同一 Apple Distribution 身份分别生成包含目标设备的两份 Ad Hoc 描述文件。如果上述标识不可用，先同步修改工程、描述文件、校验脚本和模拟器脚本。

仓库管理员应创建 ios-adhoc 环境，保护分支并要求审批。仅允许已审核代码使用签名凭据。将下列值保存在环境 Secrets 中，不要提交到 Git。

| 名称 | 内容 |
|---|---|
| IOS_P12_BASE64 | 带私钥的 Apple Distribution .p12 的 Base64 |
| IOS_P12_PASSWORD | 导出密码 |
| IOS_APP_PROFILE_BASE64 | 主应用 Ad Hoc 描述文件的 Base64 |
| IOS_WIDGET_PROFILE_BASE64 | 组件 Ad Hoc 描述文件的 Base64 |

工作流在默认分支可用后，手动勾选 sign_adhoc。签名任务只在原生构建和回归均成功后启动。产物 StudyHelper-AdHoc.ipa 单独保存 3 天。没有凭据时不会生成已签名包。
