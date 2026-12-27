# StudyHelper 工具链版本基线

最后核验日期：2026-09-29
核验平台：Windows 11 x64（10.0.26200）

本文记录当前项目已经实际构建、签名和运行验证过的工具链。路径统一使用环境变量或安装目录占位符，其他成员应按自己的安装位置调整。

## 项目版本约束

| 项目 | 当前值 | 配置来源 |
| --- | --- | --- |
| 应用包名 | `com.hdukk.studyhelper` | `AppScope/app.json5`、Android `applicationId` |
| ArkUI-X modelVersion | `26.0.0` | `oh-package.json5` |
| HarmonyOS runtimeOS | `HarmonyOS` | `build-profile.json5` |
| HarmonyOS target SDK | `26.0.0` | `build-profile.json5` |
| HarmonyOS compatible SDK | `6.1.1(24)` | `build-profile.json5` |
| Android compile SDK | API 33 | `.arkui-x/android/app/build.gradle` |
| Android target SDK | API 33 | `.arkui-x/android/app/build.gradle` |
| Android min SDK | API 26 | `.arkui-x/android/app/build.gradle` |
| Android ABI | `arm64-v8a`、`armeabi-v7a` | `.arkui-x/android/app/build.gradle` |
| iOS | 暂未验证 | 等待 macOS 与 Xcode 环境 |

## ArkUI-X 与 HarmonyOS

| 组件 | 实测版本 | 当前开发机位置/说明 |
| --- | --- | --- |
| ArkUI-X SDK | `26.0.0.28` | `%LOCALAPPDATA%\ArkUI-X\Sdk` |
| ACE 命令行 | 随 ArkUI-X SDK 26.0.0.28 | `...\arkui-x\toolchains\bin\ace.cmd` |
| HarmonyOS SDK | `26.0.0` | `<DevEco Studio 安装目录>\sdk` |
| DevEco Studio | `26.0.0.821` | Build `261.23567.138.36.2600821` |
| DevEco JBR | OpenJDK `25.0.2` | `<DevEco Studio 安装目录>\jbr` |
| ACE 使用的 Node.js | `24.11.1` | `<ACE 配置的 Node.js 安装目录>` |
| DevEco 内置 Node.js | `24.14.1` | `<DevEco Studio 安装目录>\tools\node` |
| ohpm | `26.0.0.630` | `<DevEco Studio 安装目录>\tools\ohpm` |
| Hvigor | `6.26.4` | DevEco Studio 内置 |
| ArkUI-X Hvigor 插件 | `4.26.4` | `hvigor/hvigor-config.json5` |
| OpenHarmony SDK | 未配置 | 当前项目使用 HarmonyOS，不阻塞 HAP 构建 |

## Android

| 组件 | 实测/声明版本 | 说明 |
| --- | --- | --- |
| Android Studio | `AI-261.26222.65.2614.16204760` | `<Android Studio 安装目录>` |
| Android SDK | `36.0.0` | `%LOCALAPPDATA%\Android\Sdk` |
| Android Gradle Plugin | `9.1.1` | `.arkui-x/android/build.gradle` |
| Gradle Wrapper | `9.4.0` | `.arkui-x/android/gradle/wrapper/gradle-wrapper.properties` |
| Gradle JVM | Eclipse Temurin `17.0.18` | `.arkui-x/android/gradle/gradle-daemon-jvm.properties` 固定主版本为 17 |
| 声明的 Build Tools | `30.0.3` | 已低于 AGP 9.1.1 最低要求，构建时被忽略 |
| 实际使用的 Build Tools | `36.0.0` | AGP 自动选择 |
| ADB | `37.0.1-15733141` | Android SDK Platform Tools |
| Android Emulator | `37.1.11.0` | Build `15917651` |
| 验证用系统镜像 | Android API 36、Google Play、x86_64 | AVD 名称：`medium_phone` |

## iOS

本轮未配置 Xcode、Apple Developer Team、证书或 Provisioning Profile，也未生成 `.app`/`.ipa`。iOS 构建必须在 macOS 上使用 Xcode 完成，当前状态不能视为三端交付完成。

## 环境核验命令

```powershell
# 全量环境检查
ace check -v

# HarmonyOS Debug HAP
ace build hap --debug

# Android Debug APK（同时生成 Android 端所需的 ArkUI-X assets 和原生依赖）
ace build apk --debug --target-platform x86_64

# Android APK 签名验证
apksigner verify --verbose --print-certs `
  .\.arkui-x\android\app\build\outputs\apk\debug\app-debug.apk
```

## 维护规则

1. 升级 ArkUI-X、DevEco Studio、AGP、Gradle 或目标 SDK 后，同步更新本文并重新跑 HAP/APK 构建。
2. `local.properties`、开发证书、密钥库、Provisioning Profile 和本机绝对路径不得提交到公共仓库。
3. `build-profile.json5` 的本机自动签名配置包含本机路径和加密口令；提交前必须检查差异，团队成员应分别配置自己的开发签名。
4. 发布包必须使用独立的 Release 签名，不能继续使用 Android Debug keystore 或 HarmonyOS Debug Profile。
