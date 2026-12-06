/** 关卡词库：中文释义 → 英文单词，同时提供英文 → 释义的反向题。 */

export interface WordEntry {
  word: string;
  cn: string;
  stage: number;
}

export const WORD_BANK: WordEntry[] = [
  { word: 'forest', cn: '森林', stage: 1 },
  { word: 'river', cn: '河流', stage: 1 },
  { word: 'stone', cn: '石头', stage: 1 },
  { word: 'leaf', cn: '叶子', stage: 1 },
  { word: 'light', cn: '光', stage: 1 },
  { word: 'mushroom', cn: '蘑菇', stage: 1 },
  { word: 'frog', cn: '青蛙', stage: 1 },
  { word: 'shadow', cn: '影子', stage: 1 },
  { word: 'brave', cn: '勇敢的', stage: 1 },
  { word: 'quiet', cn: '安静的', stage: 1 },
  { word: 'gather', cn: '收集', stage: 1 },
  { word: 'protect', cn: '保护', stage: 1 },
  { word: 'bridge', cn: '桥', stage: 2 },
  { word: 'harvest', cn: '收获', stage: 2 },
  { word: 'ancient', cn: '古老的', stage: 2 },
  { word: 'guard', cn: '守卫', stage: 2 },
  { word: 'spirit', cn: '灵魂；精灵', stage: 2 },
  { word: 'thunder', cn: '雷', stage: 2 },
  { word: 'crystal', cn: '水晶', stage: 2 },
  { word: 'whisper', cn: '低语', stage: 2 },
  { word: 'courage', cn: '勇气', stage: 2 },
  { word: 'rescue', cn: '营救', stage: 2 },
  { word: 'swift', cn: '迅速的', stage: 2 },
  { word: 'fragile', cn: '脆弱的', stage: 2 },
  { word: 'moss', cn: '苔藓', stage: 3 },
  { word: 'glimmer', cn: '微光', stage: 3 },
  { word: 'restore', cn: '恢复', stage: 3 },
  { word: 'shield', cn: '盾牌', stage: 3 },
  { word: 'valley', cn: '山谷', stage: 3 },
  { word: 'echo', cn: '回声', stage: 3 },
  { word: 'fierce', cn: '凶猛的', stage: 3 },
  { word: 'steady', cn: '稳定的', stage: 3 },
  { word: 'blossom', cn: '开花', stage: 3 },
  { word: 'wander', cn: '漫游', stage: 3 },
  { word: 'vanish', cn: '消失', stage: 3 },
  { word: 'guardian', cn: '守护者', stage: 3 },
];

const OPTION_COUNT = 4;

function shuffle<T>(arr: T[]): T[] {
  const a = [...arr];
  for (let i = a.length - 1; i > 0; i--) {
    const j = Math.floor(Math.random() * (i + 1));
    [a[i], a[j]] = [a[j]!, a[i]!];
  }
  return a;
}

export interface QuizQuestion {
  stem: string;
  hint: string;
  options: string[];
  answer: number;
  word: string;
}

/** 出题：一半「中→英」，一半「英→中」；干扰项从同关卡词库取。 */
export function makeQuestion(stage: number, seedWord?: string): QuizQuestion {
  const pool = WORD_BANK.filter((w) => w.stage <= stage);
  const picked = seedWord
    ? pool.find((w) => w.word === seedWord) ?? pool[0]!
    : pool[(Math.random() * pool.length) | 0]!;
  const others = shuffle(pool.filter((w) => w.word !== picked.word)).slice(0, OPTION_COUNT - 1);
  const toEnglish = Math.random() < 0.5;

  if (toEnglish) {
    const options = shuffle([picked, ...others].map((w) => w.word));
    return {
      stem: picked.cn,
      hint: '选出对应的英文单词',
      options,
      answer: options.indexOf(picked.word),
      word: picked.word,
    };
  }
  const options = shuffle([picked, ...others].map((w) => w.cn));
  return {
    stem: picked.word,
    hint: '选出正确的中文意思',
    options,
    answer: options.indexOf(picked.cn),
    word: picked.word,
  };
}
