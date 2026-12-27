# AI 问答错题接入接口

## 用途与边界

供后续学伴功能在获得用户录入意图后，把整理好的错题保存到本机错题夹。本轮只提供可调用的本地 ArkTS 接口和错题本根页面的空白占位 `ai-wrong-question-placeholder`，没有接入聊天、注册 Agent 工具或自动识题。

入口：`entry/src/main/ets/services/AIWrongQuestionService.ets`。

```typescript
saveAIWrongQuestion(store: WrongQuestionStore, folderId: number,
  input: WrongQuestionInput): Promise<WrongQuestion>
```

没有 HTTP 地址，不需要新增服务、模型或 API Key。复用应用当前已经初始化的 `StudyRepository.wrongQuestions()`，不要为每次调用打开另一份数据库。

## 入参

| 参数 | 类型 | 必填 | 含义 |
| --- | --- | --- | --- |
| store | WrongQuestionStore | 是 | 已初始化应用仓库提供的错题存储实例 |
| folderId | number | 是 | 已存在错题夹的整数编号，不用名称关联 |
| input.title | string | 是 | 非空标题，详情保存并显示完整文本 |
| input.content.text | string | 是 | 题干文字；纯图片题传空字符串 |
| input.content.images | string[] | 是 | 有序的应用私有图片 URI；纯文字题传空数组 |
| input.answer | string | 否 | 参考答案，默认空字符串 |
| input.answerImages | string[] | 否 | 参考答案图片，默认空数组，须为错题本私有图片 URI |
| input.initialAnswer | WrongQuestionContent | 否 | 原错误回答（文字/图片至少一项非空）；作为尚无 App 内提交时的“上次回答”，不改变答题时间或已回答标记 |
| input.notes | string | 否 | 备注，默认空字符串 |
| input.sourceKey | string | 否 | 需要去重时由调用方提供稳定且全局唯一的来源标识；重复来源保存会拒绝，不覆盖旧题 |

题干文字与图片不能同时为空。图片必须由错题本图片模块保存到应用私有 `wrong-question-images` 目录；不接受远程图片 URL、临时相册 URI、Base64 或模型虚构的本机路径。接入方需使用真实图片导入结果，并等待图片复制完成再调用。接口本身不下载或读取聊天附件。

## 出参

Promise 在数据库提交后返回 `WrongQuestion`：

| 字段 | 类型 | 含义 |
| --- | --- | --- |
| id / folderId | string / number | 题目稳定标识、所属夹编号 |
| title / content / answer / notes | 与上述相同 | 实际保存的完整内容 |
| _if_answered | boolean | 新题 false；每次打开详情重新置 false，提交回答后 true |
| uploadedAt | number | 本机保存时间，Unix 毫秒 |
| lastAnsweredAt / lastWrongAt | number \| null | 新题为 null，分别在提交回答、批改为错误时更新 |
| review | WrongQuestionReviewState | 难度因子、连续成功次数、复习间隔、到期时间、做错次数、上次批改时间 |
| sourceKey | string | 来源标识，没有时为空字符串 |
| answerImages | string[] | 参考答案图片，无图片时为空数组 |
| sourceWork / titlePending | string / boolean | 学习通内部的作业关联和标题待重试状态；AI 接入方无需设置，默认空字符串/false |

调用失败时 Promise reject，不返回伪成功。调用方须捕获并显示错误，例如不存在的错题夹、空内容、非法图片目录、来源重复或数据库保存失败。失败时已有题目保留；新图片的清理由接入方交给图片管理模块排队处理。

`content.images`、`answerImages` 和 `initialAnswer.images` 采用相同的私有图片要求；旧调用方式无需修改。后续提交成功后，“上次回答”优先显示该次 App 内提交，不再显示 `initialAnswer`。

## 调用示例

以下 `repository` 是页面/应用层已经打开并完成 `initialize()` 的仓库，`folderId` 来自错题夹选择结果。不要在真实接入中写死编号。

```typescript
import { saveAIWrongQuestion } from '../services/AIWrongQuestionService';
import { WrongQuestion } from '../models/WrongQuestionModels';

const saved: WrongQuestion = await saveAIWrongQuestion(repository.wrongQuestions(), folderId, {
  title: '一元一次方程的移项',
  content: { text: '求解 2x + 3 = 9，并说明移项的依据。', images: [] },
  answer: '两边同时减 3，得 2x = 6；两边除以 2，得 x = 3。',
  notes: '移项时注意符号变化。',
  sourceKey: 'ai:' + sessionId + ':' + messageId.toString()
});
// saved.id 可用于后续打开详情；只有这里 resolve 后才能提示保存成功。
```

图文输入只需将 `content.images` 改为实际图片导入结果，例如 `const uri = await pickWrongQuestionImage(context, isAndroid, false)`；返回 null 表示用户取消，不能把 null 当作图片传入。用户仍需自行核对题目及参考答案，本接口不判断答案对错。

## UI 解耦

- `WrongQuestionStore`：持久化、编号分配、排序、答题记录、来源关联和清理队列。
- `WrongQuestionStudyService`：一次打开期间的答案/备注展开、提前查看许可和已回答状态。
- `WrongQuestionReview`：复习计划计算，不依赖 UI。
- `WrongQuestionNotebookController`：应用流程、页面层级和回顾队列；通过 ports 注入图片操作和变更通知。
- Screen/Components：只负责排版、展示和事件绑定；可替换布局而保留上述逻辑。
