# StudyHelper 跨端构建与签名 Spike 报告

验证日期：2026-09-29

验证范围：HarmonyOS HAP、Android APK
iOS 状态：按当前计划暂缓

## 目标

验证当前 ArkUI-X 工程是否具备以下最小工程能力：

1. 同一套 ArkTS 代码可以生成 HarmonyOS HAP 与 Android APK。
2. 两端 Debug 产物具有可验证的签名。
3. 产物可以安装到模拟器并进入前台运行。
4. 明确后续三端交付前仍需解决的工程风险。

## 结论

本次 Spike 通过。HarmonyOS 与 Android 均已完成“构建、签名验证、模拟器安装、冷启动、前台进程确认”。当前页面仍是模板的 `Hello World`，本次只验证工程链路，不代表业务功能已经完成。

| 平台 | 构建 | 签名 | 安装与运行 | 结论 |
| --- | --- | --- | --- | --- |
| HarmonyOS | `ace build hap --debug` 成功 | Debug HAP 官方验证通过 | Pura 90 Pro 模拟器成功 | 通过 |
| Android | Gradle `assembleDebug` 成功 | Android Debug v2 签名通过 | `medium_phone` 模拟器成功 | 通过 |
| iOS | 未执行 | 未配置 | 未执行 | 暂缓 |

## 产物

### HarmonyOS

- 文件：`entry/build/default/outputs/default/entry-default-signed.hap`
- 大小：153,792 字节
- SHA-256：`ABD232FBF192900D873A21871D8F73A068927EDC1E33BA5C92DE578020A98B3C`
- 包名：`com.hdukk.studyhelper`
- Profile 类型：`debug`
- Debug 开发证书有效期：2026-09-29 至 2026-10-13

官方 `hap-sign-tool` 验证结果：

- 找到 HAP Signing Block v3。
- Code Sign 校验成功。
- SHA-256 摘要校验成功。
- Permission Sign 校验成功。
- 内嵌 Profile 校验成功，并包含当前包名。

### Android

- 文件：`.arkui-x/android/app/build/outputs/apk/debug/app-debug.apk`
- 大小：83,974,196 字节
- SHA-256：`D147E6B6DAB6B3852F18BC65BA0775516CAB350F058B0350EBE2BA33063F0938`
- applicationId：`com.hdukk.studyhelper`
- Launcher Activity：`.EntryEntryAbilityActivity`
- 签名：`CN=Android Debug, O=Android, C=US`
- 证书 SHA-256：`06561834BF5E507BAD0B384941C65999415EDE740AEC3C3529931703A717B5D4`
- APK Signature Scheme v2：通过

## 实际验证过程

### 1. 环境检查

```powershell
ace check -v
```

结果：ArkUI-X、HarmonyOS、Android、DevEco Studio 和 Android Studio 检查通过。OpenHarmony SDK 未配置，但项目的 `runtimeOS` 是 HarmonyOS，因此不影响本次目标。检查时没有外接设备，后续使用本地模拟器完成验证。

### 2. HarmonyOS 构建与签名

```powershell
ace build hap --debug
```

最终结果：`BUILD SUCCESSFUL`，`SignHap` 与测试 HAP 的签名任务均成功。

签名验证命令：

```powershell
java -jar hap-sign-tool.jar verify-app `
  -inFile entry-default-signed.hap `
  -outCertChain cert-chain.cer `
  -outProfile profile.p7b

java -jar hap-sign-tool.jar verify-profile `
  -inFile profile.p7b `
  -outFile profile-result.json
```

安装与启动验证：

```powershell
hdc uninstall com.hdukk.studyhelper  # 仅在设备中仍有旧 unsigned 包时需要
hdc install -r entry-default-signed.hap
hdc shell "aa start -a EntryAbility -b com.hdukk.studyhelper"
hdc shell "pidof com.hdukk.studyhelper"
```

模拟器中 signed HAP 安装成功，应用进入 `FOREGROUND`，Ability 为 `EntryAbility`，系统日志确认首帧绘制完成。

### 3. Android 构建与签名

```powershell
.\.arkui-x\android\gradlew.bat assembleDebug `
  --no-daemon --console=plain
```

首次构建自动补装了 Android Platform 33。APK 使用 Android Debug keystore 自动签名，`apksigner` 验证通过。

安装与启动验证：

```powershell
adb install -r app-debug.apk
adb shell am start -W -n `
  com.hdukk.studyhelper/.EntryEntryAbilityActivity
adb shell pidof com.hdukk.studyhelper
```

模拟器返回 PID，并确认 `topResumedActivity` 为 StudyHelper 的 Launcher Activity。

## 已解决问题

### HarmonyOS 初次产物未签名

初次构建时 `build-profile.json5` 没有 `signingConfigs`，因此只生成 `entry-default-unsigned.hap`。在 DevEco Studio 中启用自动 Debug 签名后，证书、密钥库和 Profile 均成功生成。

### 修改包名后 Profile 不匹配

早期签名 Profile 仍绑定旧包名 `com.example.studyhelper`，导致 `SignHap` 报错。通过 DevEco Studio 的 Signing Configs “Fix” 功能重新签发后，Profile 已绑定 `com.hdukk.studyhelper`，实际构建和独立验证均通过。

### unsigned HAP 不能直接升级为 signed HAP

模拟器曾安装旧的 unsigned HAP，直接执行 `hdc install -r` 安装 signed HAP 时返回 `install sign info inconsistent`。卸载旧包后，全新安装 signed HAP 成功并正常进入前台。后续切换签名证书或签名身份时也应按同类问题处理；卸载会清除应用本地数据，正式测试前需先备份必要数据。

### Android 缺少运行设备

本机最初没有 AVD。已安装 Android API 36 Google Play x86_64 镜像并创建 `medium_phone`，完成 APK 冷启动验证。该 AVD 已保留，模拟器在验证完成后关闭。

## 当前风险与限制

1. HarmonyOS 当前是短期 Debug 证书，2026-10-13 到期；到期前后需要重新自动签发。
2. HarmonyOS 物理机仍应补做一次安装验证。若签名正确但安装失败，应优先检查设备 UDID 和调试设备授权。
3. `build-profile.json5` 的本机签名配置包含本机绝对路径和加密口令，不应提交到公共仓库。
4. Android `release` 当前仍引用 `signingConfigs.debug`，只能用于开发验证，不属于正式发布签名。
5. Android 配置声明 `buildToolsVersion 30.0.3`，但 AGP 9.1.1 实际改用 36.0.0；后续应删除过时的显式版本。
6. Android 构建提示缺少 NDK strip 工具，Debug 包可运行，但 Release 包体积和原生库处理需要补齐 NDK 后复验。
7. `android.useAndroidX=false` 已弃用；引入现代 Android 依赖前应完成 AndroidX 迁移评估。
8. AndroidManifest 中的 `package` 属性已被 AGP 忽略，后续可在独立清理任务中移除，包名以 Gradle `namespace`/`applicationId` 为准。
9. iOS 尚未验证，必须在 macOS + Xcode 环境完成编译、签名、模拟器/真机运行和安装说明。

## 下一步建议

1. 使用一台已授权的 HarmonyOS 真机安装 signed HAP，记录设备型号、系统版本和结果。
2. 在 macOS 上补齐 Xcode、Apple Team、Bundle Identifier 和自动签名，完成 iOS Spike。
3. 在进入正式发布阶段前分别建立 HarmonyOS Release 与 Android Release 签名流程，签名文件和密码只进入安全密钥管理，不进入 Git。
4. 将本报告中的构建命令纳入后续 CI；CI 应保存构建日志与校验和，但不得输出签名密码。
