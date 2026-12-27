# 课表 Agent 整页自动定位修订与验证

后续已重建全部 19 份 HTML，并增加本机可编辑上课时间及 schema v4；以下样例内容和预期为当时记录。当前样例与双端验证见 [时间表及新样例记录](course-times-verification-2026-10-27.md)。

- 日期：2026-10-27。
- 依据：用户要求删除点选机制，读取当前整页信息并自动筛查课表区域，增加表格类型样例。
- 本文记录本次修订；首次 Agent 的真实模型、保存和回执验证保留在 [初版记录](course-agent-verification-2026-10-27.md)，不作为本次复测结果。

## 实现

1. 删除网页点击拦截、选区描边、选区状态和“点选课表区域”按钮，同时删除读取后逐项勾选区域的控件。
2. 用户点击“读取课表”后从整个当前文档开始扫描，包括屏幕外已加载内容、允许访问的框架和开放 Shadow DOM；先执行一次既有正方/强智检测，完整成功时仍走本地规则。
3. 通用路径结合星期、节次、周次、表格与记录结构自动定位课表，保留全部课程表和必要学期、表头、图例。排除无关成绩表和通知分页，避免嵌套布局表重复课程。
4. 原风格展示“已自动定位课表”只读预览。完整学期确认、允许本次 AI 识别、本地证据校验、最多两次据原文修正以及最终保存确认继续生效。

“整页”指当前已加载、允许访问的可见文字和结构，包含当前屏幕外的 DOM；不自动补取分页或尚未渲染的课程。登录表单值、密码、验证码、脚本、Cookie 和本地存储不进入快照。云端工具读取自动整理后的冻结快照。

## 新增匿名 HTML

| 文件 | 覆盖 | 独立预期 |
| --- | --- | --- |
| `scripts/fixtures/course-import/generic-portal-table.html` | 成绩表、通知分页、导航与屏幕下方的课表混排；课程表位于 form 中 | 3 门课程、3 条安排；成绩与无关分页不进入快照 |
| `scripts/fixtures/course-import/generic-detail-table.html` | 字段换序的理论课明细表及另一张实验课表 | 3 门课程、4 条安排，保留不连续节次 |
| `scripts/fixtures/course-import/generic-nested-table.html` | 外层传统布局表包裹课程表，周次在 div 图例中 | 2 门课程、2 条安排；不重复内外表 |

上述文件已加入 `course-import-fixture-server.mjs` 白名单，启动后可用 `http://127.0.0.1:18765/文件名` 在 App 中测试。原有合并单元格、ARIA 表格、转置表格、列表、网格和负例继续保留。

## 验证结果

| 检查 | 本次结果 |
| --- | --- |
| 逻辑回归与实际浏览器 DOM | 254 项通过，其中 236 项逻辑回归、18 项浏览器检查 |
| 浏览器布局与完整性 | 11 种正向布局逐字段比对通过；屏幕外课表、无关表/分页排除、多表保留、嵌套去重、同源框架和开放组件通过 |
| 失败保护 | 仅单周、缺周次、误读登录表单、隐私哨兵及无课表场景拒绝或排除正确 |
| Android APK | x86_64 debug 构建通过，原生网络/存储/WebView 组件完整性检查通过 |
| HarmonyOS HAP | debug 构建通过 |
| Android 运行 | 原有 `medium_phone`，本轮序列号 `emulator-5556`，53 项检查通过 |
| HarmonyOS 运行 | 原有 `Pura 90 Pro`，本轮 HDC 目标 `127.0.0.1:5555`，53 项检查通过 |

双端验证了三个新表格页自动定位、无点选/勾选控件、确认按钮状态、取消返回、单周拒绝、强智本地优先与冷启动。没有创建新设备、清空设备或替换个人课表。脚本在取消前后及冷启动后比较原课表日期和教学周标记。

执行命令：

```powershell
node --test scripts/test-ai-config.mjs scripts/test-ai-chat.mjs scripts/test-ai-connection.mjs scripts/test-ai-runtime-store.mjs scripts/test-course-import.mjs scripts/test-study-storage.mjs scripts/test-course-agent.mjs scripts/test-course-agent-browser.mjs
# 先完成两个平台构建，再覆盖安装、建立端口转发，最后运行设备测试。
pwsh -File scripts/course-agent-fullpage-smoke.ps1 -Platform Android -Serial emulator-5556
pwsh -File scripts/course-agent-fullpage-smoke.ps1 -Platform Harmony -Serial 127.0.0.1:5555 -DeviceToolPath 'F:\IDE\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe'
```

`course-agent-fullpage-smoke.ps1` 默认不请求模型、不保存；可加 `-UseModel` 使用设备现有连接尝试一次匿名门户样例识别，结果停在预览。配置不足时单独输出 `REAL MODEL UNAVAILABLE`，不计为真实模型通过。序列号随已有设备的启动情况变化，应先确认设备名。

## 真实模型补测

本轮初次尝试发现两台既有设备的课表工具开关均关闭，能力检查在发请求前停止。随后在 App 连接设置中沿用原连接和模型，启用课表工具能力并重新保存同一模型，完成以下补测；未新建测试设备或复制密钥到临时凭证文件。

| 设备 | 现有模型 | 匿名混排门户页结果 |
| --- | --- | --- |
| Android `medium_phone` | `qwen3.8-omni-flash` | 真实请求、工具读取及本地校验通过，得到 3 条安排；8 项运行断言通过 |
| HarmonyOS `Pura 90 Pro` | `qwen3.8-flash` | 真实请求、工具读取及本地校验通过，得到 3 条安排；8 项运行断言通过 |

两端预览均逐项核对为：线性代数 / 周三 / 1—2 节 / 1-16周 / A101 / 陈老师；数据结构 / 周一 / 3—4 节 / 1-16周(单) / B202 / 林老师；大学英语 / 周日 / 5—6 节 / 2-16周(双) / C303 / 周老师。成绩表干扰课程未进入候选。测试保留每次日期为空、保存按钮禁用的状态，从预览取消返回；本轮没有执行 AI 草稿的本机替换保存。既有存储路径由本次逻辑回归和初版手机保存证据支持。

两台设备当前保留其原模型与连接，课表工具调用已启用。

## 运行截图

- [Android 自动范围](screenshots/course-agent-fullpage-2026-10-27/android-automatic-scope.png)、[Harmony 自动范围](screenshots/course-agent-fullpage-2026-10-27/harmony-automatic-scope.jpeg)。
- [Android 明细表](screenshots/course-agent-fullpage-2026-10-27/android-detail-tables.png)、[Harmony 明细表](screenshots/course-agent-fullpage-2026-10-27/harmony-detail-tables.jpeg)。
- [Android 真实模型预览](screenshots/course-agent-fullpage-2026-10-27/android-real-model-preview.png)、[Harmony 真实模型预览](screenshots/course-agent-fullpage-2026-10-27/harmony-real-model-preview.jpeg)。

本次产物 SHA-256：

```text
APK 2DFFB6394B22B8C6417451D06FCFDC94060464715E70FF42203A9FCD81079766
HAP 782F2EC8F1D0A223E00DD99381AB80BE3268830853D6AF0CC414BF810209EC0B
```

这些匿名测试不等于已适配每所学校；图片/Canvas、受限跨域框架、未完整加载的课表仍按明确错误处理。
