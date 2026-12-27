# 错题本功能复原验收（2026-12-01）

## 基准与保护范围

基于用户已拉取并验证可读取作业的 e015dbd。作业连接屏幕、作业采集服务、浏览器标识、作业同步图、作业Agent图和原有启动测试保持完全一致，见 scripts/test-homework-preserved.mjs。未修改当前作业读取的首次导航、登录、轮询或超时逻辑。

错题导入单独采用相同启动方式：Web.src直接加载学习空间，绑定控制器不再次跳转；首次加载有30秒超时和重试。复用默认Web登录会话，登录入口为 https://passport2.chaoxing.com/，课程以原生列表选择。课程与作业列表沿用 HOMEWORK_PAGE_SCRIPT 和300ms轮询，在此基础上增加已批改错题解析。

## 本次恢复与人工验收

1. 错题本和错题夹：少量卡片从顶部排列；搜索位于工具栏下方，输入变化合并200ms筛选。文件夹图标按0、1、2、3至10、大于10题分五档。
2. 图片：题干、答案、上次回答和批改面板图片可点击全屏，支持双指缩放/旋转、单指拖动、轻点/返回关闭；回答编辑框缩略图不触发查看器。
3. 回答：逐题文字及图片草稿变化即在本地保存；离开补存；提交成功更新最新回答并清草稿，失败保留旧回答与草稿。上次回答位于备注前，与答案独立折叠，共享本次查看许可和_if_answered。
4. 回顾：错题夹右上角进入，题量为1至夹内真实总量。使用学伴API和LangGraph工具选择并固定本轮题序，自由下一题/跳页；失败明确提示，用户可选本地SM-2回顾，不静默回退。
5. 学习通：复用设置中的登录会话、原生选择课程，遍历已完成/已批改作业；先按账号+课程+班级+作业ID查账本，再读详情。保存题目文字/图片、答案及图片、原回答、教师批语（合并答案）；标题调用学伴API生成，失败使用可辨识标题且可重试。单题删除释放对应作业读取记录，重读只补缺失题；清空联动账本和图片清理。
6. 旧数据：保留v6/v7至v8增量迁移，兼容先前已升级v8的本机数据，不清库。

## 验证记录

- 699项自动测试通过，0失败、0跳过。包括上述六份作业文件摘要保护、两类Web启动、模拟网页DOM、先去重后读取、DB迁移/草稿/删除、真实LangGraph工具循环。
- 鸿蒙assembleHap通过。仍有平台API兼容性warning；未配置签名，产物为unsigned HAP。
- Android arm64调试APK构建通过，安装包原生组件检查通过。构建工具临时写入的ABI/测试Activity配置已撤回，项目原配置保持不变。
- 独立只读代码审查未发现可确证的重要问题。
- 测试日志：`.local/reapply-all-tests.log`；构建日志：`.local/reapply-hap.log`、`.local/reapply-android.log`。
- 便于本轮人工测试的产物：`.local/wrong-question-reapply-20261201/StudyHelper-reapplied-unsigned.hap`、`.local/wrong-question-reapply-20261201/StudyHelper-reapplied-arm64.apk`。
- 真实账号的完整导入、实际设备图片手势与键盘表现须人工验收；自动测试和编译成功不代表已完成这些实测。
- 未操作设备、未安装、未清数据、未提交或推送。文档旧/新归档保留。

[本次执行计划](superpowers/plans/2026-12-01-wrong-question-reapply.md) · [AI错题接口说明](wrong-question-notebook-api.md)

## 后续：错题采集跳登录页的误判修正

用户反馈课程可加载，但获取错题再次出现登录页。代码复现确认：原界面用提示文字包含“登录/验证”决定跳登录，读取超时提示“页面未完整加载，请检查网络或登录状态”也会触发。现改为仅采集服务明确返回needsLogin时打开登录，普通超时保留失败信息；明确会话失效后停止后续课程/作业请求。

新增4项回归测试先失败后通过；全套703项通过，鸿蒙构建通过。作业读取六文件摘要校验仍通过。本机只读日志的URL已被系统脱敏，不能据此确定真实失败页面；本次用户实测的完整提示及平台仍待补充，尚不宣称真实错题导入已解决。新HAP：`.local/wrong-question-login-20261201/StudyHelper-login-fix-unsigned.hap`。此前Android测试包尚不包含此修正。

## 鸿蒙截图后续排查

截图显示同一课程三份作业均为页面未完整加载，之后被旧提示文字判定跳登录。正常作业解析在mark_title父元素内查resultNum，错题解析只查mark_title后代，标题与分数并列会导致错题页面一直不就绪。新增并列标题/分数的浏览器DOM回归测试先失败后通过，错题解析改为沿用作业的父元素查找方式，逐题批改校验保持。全套704项测试通过，鸿蒙构建通过；受保护作业文件未变。

真实故障页面结构尚未读取，已询问用户是否允许只读网页诊断（原授权限日志），未经答复不得读取真实网页。此次未操作/安装模拟器。新HAP：`.local/wrong-question-login-20261201/StudyHelper-detail-fix-unsigned.hap`。仍需用户在DevEco运行当前代码验证实际导入。

## 用户确认：按逐题得分判断错题

本节取代此前基于逐题对错标记的判断规则。每道题的得分低于该题满分就导入（包括0分及部分得分），达到该题满分则跳过。对错图标不再参与判断，整份作业的总分不用于推算单题分数。支持题内明确分数字段、得分/满分文字、分数比和标题括号内的题目分值；缺失/待批阅/无效分数明确报错，不把未完成读取记入作业账本。

新增无图标分数样例，覆盖部分得分、0分、满分、相矛盾图标、小数、缺失/异常分数及答案数字不能当分数。706项全套测试通过，鸿蒙构建通过，作业读取保护测试通过。模拟网页测试不替代真实学习通DOM适配实测。

测试：`scripts/fixtures/wrong-questions/graded-scores.html`、`scripts/test-chaoxing-wrong-browser.mjs`。日志：`.local/wrong-score-all-tests.log`、`.local/wrong-score-hap.log`。HAP：`.local/wrong-question-login-20261201/StudyHelper-score-rule-unsigned.hap`。未安装/操作设备，未提交或推送。

## 用户真实HTML：题目容器与平台题ID

首次读取用户Desktop/1.html成功（73390字节）：作业外层为div.fanyaMarking.TiMu#fanyaMarking，内部8个div.marBom60.questionLi.singleQuesId；每题使用id=question加数字、data=相同数字。旧选择器把整份作业外层当成一题，且未读取这两类真实标识。已改为选择题目叶节点并支持真实data/id标识。按已观察真实结构补充回归测试，浏览器13项、服务及作业保护22项通过。

继续检查答案/图片结构时用户文件已从原路径消失（ENOENT，Desktop也无HTML），已请求新路径或放回文件。实际原HTML的完整解析及答案/图片核对尚未完成，本轮不得宣称真实导入全流程已解决；未经许可不读取模拟器网页。

## 真实HTML完整适配与GitHub交叉核对

文件已放回，并先复制到Git忽略的`.local/wrong-question-login-20261201/user-work-original.html`。真实离线页面识别8题，无解析问题，按逐题得分提取第1题0/2分、第6题14/20分。标准答案改读`.rightAnswerContent`，原回答改读`.stuAnswerContent`，不再混入隐藏无障碍文字及评分数字。第1题答案C、原回答B；第6题题干图1张、答案图1张、原回答图2张。

真实原回答图片还来自p.cldisk.com，增加此精确域名支持。电脑请求这4个真实图片地址时，缺少网页请求头均403；带来源页Referer及现有移动浏览器User-Agent后，4张均为HTTP200图片（两张ananas图片跟随HTTPS重定向）。错题图片下载同步补齐这两个请求头，Cookie仍仅向对应图片域名获取，不修改作业读取。

新增匿名真实模板`fanya-real-graded-anonymized.html`：保留真实题目/答案布局，替换平台ID和图片路径，移除个人信息/隐藏参数/脚本/事件。浏览器解析及导入服务联调用例验证2道题、4次图片下载、标题接口调用和账本避免重读。原文件实测输出保存在`.local/wrong-question-login-20261201/user-after-output.json`，图片HTTP结果在同目录`user-image-check-with-headers.json`，均不上传Git。711项全套测试通过，鸿蒙构建通过，真实设备在线导入仍待用户重新运行验收；未操作设备/安装/清数据/提交推送。

按用户要求重点核对适配学习通的GitHub实现：

- [suyu-ops/chaoxing-question-exporter](https://github.com/suyu-ops/chaoxing-question-exporter)：已查看提取源码的作业结构优先级、rightAnswerContent/stuAnswerContent及逐题分数处理。与本次真实HTML适配交叉核验；源码GPL-3.0，未整段引入第三方脚本。
- [TansyZenix/Chaoxing-Learning-Task-Crawler](https://github.com/TansyZenix/Chaoxing-Learning-Task-Crawler/blob/master/test01.py)：直接使用questionLi、mark_name、mark_answer/rightAnswerContent提取学习通已批改作业，与本次真实结构相符。
- [chenhuilin2/chaoxing-work-export](https://github.com/chenhuilin2/chaoxing-work-export)：已阅读项目说明，作为后续其它题型/富文本结构参考，不作为本次已验证兼容的证据。

最新HAP：`.local/wrong-question-login-20261201/StudyHelper-real-html-fix-unsigned.hap`。此前Android包尚不包含这些后续修正。

## 缺少单题满分时的正确性判断（用户已要求补充）

借鉴学习通专用项目suyu-ops/chaoxing-question-exporter的“平台逐题判定＋客观题答案规范化比较”思路，独立补充本机解析。规则：有有效逐题得分/满分时仍按分数判断（包括主观题部分得分）；缺少单题满分时使用明确的逐题正确/错误标记；没有标记时仅对单选、多选和判断题的明确答案作规范化比较，多选不受字母顺序/分隔符影响，判断题统一对/错及常见符号。主观题不做字符串猜判；标记冲突、待批阅或依据不充分时保持错误提示，不伪装采集完成，也不均摊题型总分推算单题满分。

第二份真实HTML已保留为匿名样例fanya-real-no-question-max.html（23题），测试平台标记和去掉标记后的客观题答案比较都只导入第14题。两份原始HTML也重新直接离线执行同一解析脚本：第一份8题提取1、6，第二份23题提取14，均complete=true且issues为空。原始离线输出仅保存在Git忽略目录first-after-verdict.json和second-after-verdict.json。

713项全套测试通过，鸿蒙构建通过，作业读取文件保护通过。构建日志.local/wrong-verdict-hap.log，测试日志.local/wrong-verdict-all-tests.log。最新HAP：.local/wrong-question-login-20261201/StudyHelper-verdict-fix-unsigned.hap。仍须用户在设备重新运行验证在线采集；未操作设备、未安装、未清数据、未提交推送。
