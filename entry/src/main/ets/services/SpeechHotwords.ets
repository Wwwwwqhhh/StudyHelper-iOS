
const BUILT_IN_STUDY_HOTWORDS: string[] = [
  '课堂笔记', '课程作业', '小组作业', '实验报告', '课程设计', '文献综述', '参考文献', '毕业论文',
  '开题报告', '论文答辩', '期中考试', '期末考试', '复习提纲', '历年真题', '大学英语四级', '大学英语六级',
  '高等数学', '线性代数', '概率论', '数理统计', '大学物理', '大学英语', '计算机基础', '数据结构', '程序设计',
  '微积分', '中值定理', '拉格朗日', '泰勒展开', '矩阵运算', '假设检验', '回归分析', 'Python', 'LaTeX'
];

export interface SpeechHotwordSettings {
  words: string[];
  courseWords: string[];
}

export function speechHotwordSettings(): SpeechHotwordSettings {
  return { words: [], courseWords: [] };
}

export function normalizeSpeechHotwords(words: string[]): string[] {
  const result: string[] = [];
  const keys: Set<string> = new Set<string>();
  for (const raw of words) {
    if (typeof raw !== 'string') continue;
    const word: string = raw.trim().replace(/\s+/g, ' ');
    const key: string = word.toLowerCase();
    if (word.length < 2 || !/^[\u3400-\u9fffa-zA-Z0-9][\u3400-\u9fffa-zA-Z0-9 .·+&()（）-]*$/.test(word) ||
      keys.has(key)) continue;
    keys.add(key);
    result.push(word);
  }
  return result;
}

export function activeSpeechHotwords(settings: SpeechHotwordSettings, currentCourses: string[]): string[] {

  const current: string[] = normalizeSpeechHotwords(currentCourses);
  const selected: string[] = settings.courseWords.filter((word: string): boolean => current.includes(word));
  const candidates: string[] = settings.words.concat(BUILT_IN_STUDY_HOTWORDS, selected);
  return normalizeSpeechHotwords(candidates);
}
