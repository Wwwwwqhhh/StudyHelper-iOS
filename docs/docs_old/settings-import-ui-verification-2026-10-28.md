# 设置入口与课表导入页整理

日期：2026-10-28。继续使用原有纸色、森林绿、圆角卡片和字体排版。

## GitHub 检查点

按要求先将改动前的当前项目提交到 `main` 并推送 `origin/main`：

- 提交：`79729ab701ba5d18d372154b58aeb16e44905767`。
- 提交信息：`未完善的课表实现`。
- [GitHub 提交](https://github.com/James-J-Z/StudyHelper/commit/79729ab701ba5d18d372154b58aeb16e44905767)。

代码、文档、匿名测试样例与既有验证截图一并进入检查点。本机 `build-profile.json5` 的签名口令及个人签名路径留在本地，未推送。以下界面调整在该检查点之后完成，作为独立提交保存。

## 界面与交互

首页右侧的“未导入”文字及顶部模式徽标已移除。已导入时原有教学周显示继续使用。

右上角改为真正的齿轮图标，无障碍名称为“设置”。四个主页面共用该入口，打开独立设置页，集中提供：

1. 编辑上课时间。
2. AI 连接设置。
3. 清除当前课表。

课表页移除编辑时间、清除课表按钮；学伴页移除连接设置按钮。时间编辑取消、保存或系统返回均回到设置页；AI 连接关闭或系统返回也回到设置页。设置页关闭后回到原主页面。无课表时清除项禁用；有课表时继续使用原生二次确认，取消不改动课表。

导入页将后退、刷新、网址输入和前往图标放进同一条圆角地址栏。按钮保留“后退 / 刷新 / 前往”无障碍名称，底部只保留读取课表操作。地址栏支持键盘前往；选择模板、登录、读取、AI 授权和最终保存流程继续保留。

`target="_blank"` 链接在点击时切换为当前窗口导航；脚本 `window.open` 的 http/https 地址仍转入当前 WebView。此处理兼容当前 ArkUI-X SDK 缺少跨端新窗口接口的限制。

## 导入提示弹窗

新增统一的 `ImportNotice`。以下动态提示不再挤进页面正文：

| 来源 | 弹窗内容 |
| --- | --- |
| 网址校验 | 无效地址、端口、脚本或非 http/https 地址 |
| HTTP 地址 | 现有明文 HTTP 提醒 |
| 网页 | 主页面加载失败、新窗口处理失败 |
| 读取 / AI | 页面不完整、读取超时、模型配置或请求错误、页面变化、识别或校验失败 |
| 预览 | 解析错误、警告、本地规则自动匹配、学期未识别、去重提示 |
| 日期 | 格式、年份范围、无效年月日 |
| 保存 | 父页面返回的保存错误或无法确认保存结果 |

弹窗可通过“关闭”“知道了”、遮罩或系统返回关闭。长文本在弹窗中滚动。预览中的“查看导入提示”可以重新打开候选提示。日期说明、识别进度和用户需要完成的确认操作继续显示在相应位置。

关闭弹窗仅收起提示，不清除候选错误、不使无效日期通过校验、不自动确认替换、不触发保存。主页面加载错误才显示网页失败弹窗，避免零散子资源错误反复打断操作。

## 验证方式

使用原有 Android `medium_phone`（`emulator-5556`）和 HarmonyOS `Pura 90 Pro`（`127.0.0.1:5555`）。没有创建新设备，没有卸载应用或清空应用数据。测试中时间表按原值保存一次，验证保存返回设置；模型连接只打开、关闭，未修改。

纯逻辑、数据库和实际浏览器提取回归共 **272 项通过，0 失败**。日志：`.local/settings-regression.log`。

| 原生设备 | 最终交互检查 | 本地日志 |
| --- | --- | --- |
| Android medium_phone | 57 项通过 | `.local/settings-android-ui.log` |
| HarmonyOS Pura 90 Pro | 56 项通过 | `.local/settings-harmony-ui.log` |

两端均以最终安装包完成验证。Android 有已有课表，检查清除确认后取消；Pura 当前无课表，检查清除项禁用，因此检查数量相差一项。

原生交互脚本为 `scripts/settings-import-ui-smoke.ps1`，覆盖：

- 删除旧徽标、齿轮入口和三个设置项；设置子页面保存、取消及系统返回；课表与学伴旧入口移除。
- 已有课表的清除确认取消，以及无课表时清除项禁用。
- 无效网址弹窗可关闭、系统返回仅关闭弹窗、相同错误可再次触发。
- HTTP 提醒、地址栏后退、刷新、新窗口链接及加载完成地址。
- “其他教务系统”自动匹配正方本地规则，原生预览显示三条安排；提示关闭与重新查看。
- 不存在的日期仍禁止保存，修改为有效日期后恢复日期说明。
- 单周 / 不完整页面明确拒绝并弹窗，关闭后仍无候选保存入口。
- 不可达本机端口触发网页加载失败弹窗，关闭后可继续操作导入页。

本轮导入测试未替换已有课表，也未发起新的真实模型请求。未知系统的 AI 语义识别和真实模型验收见之前的课表 Agent、整页识别与时间表记录；本轮回归检查入口、浏览和提示呈现。

Android WebView 在历史导航后可能保留旧的无障碍网页文本。脚本用 `onPageEnd` 更新的原生网址和读取按钮状态判断导航完成，并结合截图核对页面；原生候选和弹窗继续检查具体文字。

鸿蒙热启动曾遗留 18765 的旧转发监听；重启现有 Pura 后重连 HDC、恢复反向映射解决，没有重建模拟器或清理应用数据。脚本现在遇到转发失败会明确报错，避免将白页误判为导入问题。

## 构建产物

两端调试构建成功，已覆盖安装到上述现有设备。数据库仍为 schema v4，本轮未改数据库结构。

| 产物 | SHA-256 |
| --- | --- |
| `.arkui-x/android/app/build/outputs/apk/debug/app-debug.apk` | `07CCF8D9F80F562E8B2FFF5B9B830BF444AEE281D71FF886A6E6376767F2B9A6` |
| `entry/build/default/outputs/default/entry-default-signed.hap` | `F841B853CD59EC852584E629EBDD355CB44A16ACBCCB38E416B27B0692595A69` |

原有 SDK 设备能力及 Android 构建工具提示仍存在，本轮构建成功不代表所有真机或学校认证流程均已验证。

## 界面截图

| 界面 | Android | HarmonyOS |
| --- | --- | --- |
| 首页与齿轮 | [截图](screenshots/settings-import-2026-10-28/android-home.png) | [截图](screenshots/settings-import-2026-10-28/harmony-home.jpeg) |
| 集中设置 | [截图](screenshots/settings-import-2026-10-28/android-settings.png) | [截图](screenshots/settings-import-2026-10-28/harmony-settings.jpeg) |
| 地址栏 | [截图](screenshots/settings-import-2026-10-28/android-browser-toolbar.png) | [截图](screenshots/settings-import-2026-10-28/harmony-browser-toolbar.jpeg) |
| 预览提示弹窗 | [截图](screenshots/settings-import-2026-10-28/android-preview-dialog.png) | [截图](screenshots/settings-import-2026-10-28/harmony-preview-dialog.jpeg) |
| 关闭提示后的预览 | [截图](screenshots/settings-import-2026-10-28/android-clean-preview.png) | [截图](screenshots/settings-import-2026-10-28/harmony-clean-preview.jpeg) |
| 不完整课表提示 | [截图](screenshots/settings-import-2026-10-28/android-partial-dialog.png) | [截图](screenshots/settings-import-2026-10-28/harmony-partial-dialog.jpeg) |
| 网页加载错误 | [截图](screenshots/settings-import-2026-10-28/android-network-error-dialog.png) | [截图](screenshots/settings-import-2026-10-28/harmony-network-error-dialog.jpeg) |
