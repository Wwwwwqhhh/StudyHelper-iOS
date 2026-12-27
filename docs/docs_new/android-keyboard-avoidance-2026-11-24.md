# Android 键盘上方黑色空白排查与修复

## 现象与现场证据

用户在 Android 的学伴输入框和内置浏览器中复现：键盘上方持续存在黑色空白。
本轮只调整 Android，鸿蒙端尚未实测，也未变更其键盘策略。

2026-11-24 连接用户的 Android 14 手机（23077RABDC），仅读取系统窗口和进程日志，未操作界面。
屏幕 1080 × 2460，密度 2.75；当前输入法为小米版百度输入法。

- 键盘弹出前，ArkUI-X 渲染区域为 1080 × 2226 px。
- 弹出后，Android 的 `adjustResize` 先把渲染区域缩成 1080 × 1452 px，减少 774 px。
- 随后 ArkUI-X 又收到 `keyboardHeightChanged height 774`。

这说明外层窗口缩放与内层键盘通知同时存在，支持重复避让的排查方向。
黑块是否完全由此造成，仍以修复包的真机复测为准。

## 本次修改

Android Activity 改为 `adjustNothing|stateHidden`，由 ArkUI-X 已有的独立键盘高度检测继续通知页面；
在主页面成功加载后，仅 Android 设置 `KeyboardAvoidMode.RESIZE`。
外层渲染区域保持完整尺寸，页面根据键盘缩小一次；聊天消息区和浏览器现有的弹性布局随页面重新布局。
不对页面内容添加手工键盘高度 padding 或平移，避免再叠加一层避让。

加入 `StudyHelperKeyboard` 尺寸日志：

- Android：键盘高度、内容区高度与屏幕底部坐标，单位 px。
- ArkUI 根页面：页面宽高，单位 vp。
- 配置失败会记录错误，不记录输入内容、账号或密钥。

用户随后要求“今日／课表／作业／学伴”始终固定在最底下，不被键盘抬起。
因此把导航栏从随页面缩小的纵向内容布局中移至独立底部层。
Android 通过完整窗口高度与页面高度的差值，将导航栏保持在完整窗口底部、键盘后方。
键盘收起时，内容为导航栏保留 78 vp；键盘打开时取消这段占位，让聊天输入区正常靠近键盘。
只有导航层调整位置，聊天和网页内容仍只由 ArkUI 避让一次。

完整窗口高度使用 `getWindowProperties()` 和 `windowSizeChange` 获取并转换为 vp，支持窗口旋转或改变尺寸。
窗口销毁时移除本次注册的监听并清除旧尺寸。没有使用当前 ArkUI-X 26.0 SDK 尚不支持的 `keyboardHeightChange` 订阅。

## 验证和人工复测

新增 `scripts/test-keyboard-layout.mjs` 验证 Android 页面加载后的策略、鸿蒙策略隔离、加载失败路径、窗口尺寸转换和监听清理。
首轮黑块修复先观察 Android 策略测试在原代码上失败，再实现修改；当时全部 537 项 Node 逻辑测试通过，无失败或跳过。
首轮使用 `:app:assembleDebug --offline --console=plain` 完整构建成功，耗时 5 分 39 秒。
检查实际 APK 的清单，`windowSoftInputMode=0x32`（`stateHidden|adjustNothing`），无 `testOnly` 标记；
ArkTS 资源及三种 ABI 的网络、存储、Web、语音运行库均存在，未捆绑模型权重。
构建仍有现存的弃用与原生库符号处理警告，本轮未扩展清理。

这些检查不能代替黑块的真机验收。已读取修复前现场；截至交付时，修复包由用户自行覆盖安装并待复测。
为区别此前 APK，另存为 `.local/keyboard-layout-20261124/StudyHelper-Android-keyboard-20261124.apk`。

### 固定底部导航的追加验证

追加的窗口尺寸与监听清理用例先在原实现上失败，修改后键盘专项 5 项通过。
完整 Android APK 再次构建成功，耗时 1 分 45 秒。三种 ABI 的运行库、ArkTS 资源与实际清单再次检查通过。
本次安装包为 `.local/keyboard-fixed-tabs-20261124/StudyHelper-Android-keyboard-fixed-tabs-20261124.apk`，
大小 192234088 字节，SHA-256 为 `0420088DF75F9A3E25D8DAC46F2028F84A863A74565C7E149EBD31D2443FEF0C`。
请使用这一追加版本验收导航位置，首轮安装包不包含固定导航的改动。

本次全量检查并非全绿：首次并行运行 539 项中 537 项通过，最后在构建结束后串行运行 539 项中 538 项通过、1 项失败，无跳过。
串行仍失败的用例是 `display formulas do not multiply surrounding blank lines into empty message rows`，
错误为 `pageFor` 等待 `window.studyHelperMath` 初始化超过 30 秒，位置在 `scripts/test-chat-math.mjs:264`。
它是现有的桌面公式浏览器测试；本次没有修改公式模块、资源或该测试脚本，超时原因尚未确认。

此前并行或单独复测中还出现过以下失败；它们在最终串行运行中通过：

- `all four delimiters, fractions, powers, sums and matrices render`
- `height is delivered even when hidden native WebView animation frames are paused`
- `original integral example renders offline with local fonts at narrow phone width`
- `assistant Markdown lays out Chinese headings, strong text, lists, separators and tables with math`
- `code examples, ordinary prices and unmatched delimiters remain readable text`

本轮保留失败日志，不将构建成功表述为全量测试通过。追加日志在 `.local/keyboard-fixed-tabs-20261124/`，
包括 `node-tests.log`、`chat-math-recheck.log`、`node-tests-serial.log` 和 `assemble-debug.log`。

请自行覆盖安装修复 APK，再检查：

1. 学伴点击输入框，黑块是否消失，输入文字和发送按钮是否可见。
2. 内置浏览器分别输入地址栏、网页表单，检查网页内容与输入位置是否正常。
3. 反复展开/收起键盘，切换中英文与输入法面板，确认没有残留空白或错位。
4. 收起键盘后，页面高度和滚动操作是否恢复；作业编辑和连接设置输入框是否正常。
5. 键盘打开时，四项导航不应出现在键盘上方，输入区与键盘之间不应留下导航栏的空白占位。
   收起键盘后导航应在原来的底部位置，四个入口仍可切换。

如果仍异常，保持现场读取日志。预期 Android 外层内容高度不再随键盘减少，
由 ArkUI 页面完成避让；结合键盘占用区域、页面高度与黑块位置判断下一步，不直接叠加额外补偿。

本机日志存放在 Git 忽略目录 `.local/keyboard-layout-20261124/`，包括修复前窗口信息、测试和构建记录。
