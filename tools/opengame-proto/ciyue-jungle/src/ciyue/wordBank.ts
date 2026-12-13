/** Gloss → correct English + distractors for 词跃丛林. */
export type WordRound = {
  gloss: string;
  correct: string;
  distractors: [string, string];
};

export const WORD_BANK: WordRound[] = [
  { gloss: '森林', correct: 'forest', distractors: ['brave', 'candy'] },
  { gloss: '勇敢', correct: 'brave', distractors: ['forest', 'quiet'] },
  { gloss: '糖果', correct: 'candy', distractors: ['leaf', 'jump'] },
  { gloss: '叶子', correct: 'leaf', distractors: ['tree', 'soft'] },
  { gloss: '跳跃', correct: 'jump', distractors: ['run', 'fall'] },
  { gloss: '安静', correct: 'quiet', distractors: ['loud', 'happy'] },
  { gloss: '树木', correct: 'tree', distractors: ['rock', 'path'] },
  { gloss: '柔软', correct: 'soft', distractors: ['hard', 'cold'] },
  { gloss: '奔跑', correct: 'run', distractors: ['walk', 'sit'] },
  { gloss: '小路', correct: 'path', distractors: ['gate', 'river'] },
  { gloss: '河流', correct: 'river', distractors: ['cloud', 'stone'] },
  { gloss: '云朵', correct: 'cloud', distractors: ['wind', 'moon'] },
  { gloss: '月亮', correct: 'moon', distractors: ['star', 'sun'] },
  { gloss: '星星', correct: 'star', distractors: ['moon', 'dust'] },
  { gloss: '温暖', correct: 'warm', distractors: ['cold', 'dark'] },
  { gloss: '明亮', correct: 'bright', distractors: ['dim', 'heavy'] },
  { gloss: '轻盈', correct: 'light', distractors: ['heavy', 'thick'] },
  { gloss: '花园', correct: 'garden', distractors: ['field', 'house'] },
  { gloss: '蘑菇', correct: 'mushroom', distractors: ['flower', 'berry'] },
  { gloss: '花朵', correct: 'flower', distractors: ['grass', 'seed'] },
];

export function shuffleInPlace<T>(arr: T[], rng: () => number = Math.random): T[] {
  for (let i = arr.length - 1; i > 0; i--) {
    const j = Math.floor(rng() * (i + 1));
    [arr[i], arr[j]] = [arr[j], arr[i]];
  }
  return arr;
}

export function pickRound(used: Set<string>): WordRound {
  const pool = WORD_BANK.filter((w) => !used.has(w.correct));
  const src = pool.length > 0 ? pool : WORD_BANK;
  return src[Math.floor(Math.random() * src.length)];
}

export function layoutChoices(round: WordRound): string[] {
  const words = [round.correct, ...round.distractors];
  return shuffleInPlace(words);
}
