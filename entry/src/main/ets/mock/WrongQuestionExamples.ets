import { WrongQuestionExampleFolder } from '../models/WrongQuestionModels';


export function createWrongQuestionExamples(image: string,now: number): WrongQuestionExampleFolder[] {
  const hour: number=3600000;
  return [
    {name:'示例·数学',questions:[
      {input:{title:'一元一次方程练习题目',content:{text:'解方程：3(x − 2) = 2x + 5。请写出移项与化简过程。',images:[]},
        answer:'3x − 6 = 2x + 5，所以 x = 11。代入原式，两边都等于 27。',
        notes:'这是示例数据。可以测试提前查看答案、折叠备注、重新回答和自行批改；不需要连接模型。'},uploadedAt:now-96*hour,lastAnsweredAt:null,lastWrongAt:null},
      {input:{title:'二次函数顶点与最值的综合练习示例',content:{text:'已知 f(x) = x² − 4x + 3。求顶点坐标、对称轴以及函数的最小值。',images:[]},
        answer:'配方得 f(x) = (x − 2)² − 1。顶点为 (2, −1)，对称轴为 x = 2，最小值为 −1。',
        notes:'示例历史时间并非你的真实学习记录。长标题用于检查卡片截断，详情应显示完整标题。'},uploadedAt:now-72*hour,lastAnsweredAt:now-48*hour,lastWrongAt:now-48*hour}
    ]},
    {name:'示例·物理',questions:[
      {input:{title:'串联电路纯图片示例',content:{text:'',images:[image]},
        answer:'串联总电阻 R = 2 Ω + 4 Ω = 6 Ω。电流 I = U / R = 12 V / 6 Ω = 2 A。',
        notes:'题目只有图片。可检查图片显示、文字或图片作答，以及清空后本地图片副本的删除。'},uploadedAt:now-36*hour,lastAnsweredAt:now-24*hour,lastWrongAt:now-24*hour},
      {input:{title:'图文组合电功率练习',content:{text:'根据下图的串联电路，求 R₂ 消耗的电功率，并说明为什么不能直接使用电源电压计算 R₂ 的功率。',images:[image]},
        answer:'串联电流为 2 A，因此 P₂ = I²R₂ = 2² × 4 = 16 W。R₂ 两端电压为 8 V，并非电源的 12 V。',
        notes:'此题与纯图片题共用一张示例图。正文文字和图片都应保留，图片不应超出页面宽度。'},uploadedAt:now-12*hour,lastAnsweredAt:null,lastWrongAt:null}
    ]},
    {name:'示例·英语',questions:[
      {input:{title:'过去完成时选择练习',content:{text:'选择并说明理由：By the time we arrived, the movie _____.\nA. begins\nB. has begun\nC. had begun\nD. will begin',images:[]},
        answer:'C. had begun。电影开始发生在“我们到达”这个过去时间点之前，因此使用过去完成时。',
        notes:'可先写出选择与理由，提交后展开答案，再点击“正确”或“错误”。'},uploadedAt:now-8*hour,lastAnsweredAt:now-4*hour,lastWrongAt:null},
      {input:{title:'答案备注留空示例',content:{text:'将这句话译成英语，并检查自己的表达：\n每天坚持复习，比考前临时突击更有效。\n\n本示例有意不填写参考答案和备注，用于检查展开后的空内容提示。',images:[]},answer:'',notes:''},
        uploadedAt:now-hour,lastAnsweredAt:null,lastWrongAt:null}
    ]}
  ];
}
