/**
 * 单词守卫答题卡：题干与选项在同一张卡内，垂直间距小，眼睛不需要在屏幕上下跳跃。
 * 出题期间战场时间降到 0.15 倍速，答错不中断节奏。
 */
import { makeQuestion, type QuizQuestion } from '../../data/wordBank';

export interface QuizHandlers {
  onResult: (correct: boolean, word: string) => void;
}

export class WordQuiz {
  readonly root: HTMLElement;
  private handlers: QuizHandlers;
  private question: QuizQuestion | null = null;
  private locked = false;
  private stage = 1;

  constructor(host: HTMLElement, handlers: QuizHandlers) {
    this.handlers = handlers;
    this.root = document.createElement('div');
    this.root.className = 'quiz-layer';
    this.root.hidden = true;
    host.appendChild(this.root);
  }

  get active(): boolean {
    return !this.root.hidden;
  }

  setStage(stage: number): void {
    this.stage = stage;
  }

  open(kind: 'wave' | 'boss', wave: number, word?: string): void {
    this.question = makeQuestion(this.stage, word);
    this.locked = false;
    const q = this.question;
    const label = kind === 'boss' ? `首领波 · 第 ${wave} 波` : `第 ${wave} 波`;

    this.root.innerHTML = `
      <div class="quiz-card">
        <div class="quiz-top">
          <span class="quiz-tag">${label}</span>
          <span class="quiz-hint">${q.hint}</span>
        </div>
        <div class="quiz-stem">${q.stem}</div>
        <div class="quiz-options">
          ${q.options
            .map((o, i) => `<button type="button" data-opt="${i}">${o}</button>`)
            .join('')}
        </div>
        <div class="quiz-foot">答对：全体落雷 + 攻速提升　答错：怪物短暂加速</div>
      </div>
    `;
    this.root.hidden = false;
    this.root.querySelectorAll<HTMLButtonElement>('[data-opt]').forEach((btn) => {
      btn.addEventListener('click', () => this.pick(Number(btn.dataset.opt)));
    });
  }

  private pick(index: number): void {
    if (this.locked || !this.question) return;
    this.locked = true;
    const correct = index === this.question.answer;
    this.root.querySelectorAll<HTMLButtonElement>('[data-opt]').forEach((btn) => {
      const i = Number(btn.dataset.opt);
      if (i === this.question!.answer) btn.classList.add('right');
      else if (i === index) btn.classList.add('wrong');
      btn.disabled = true;
    });
    const card = this.root.querySelector('.quiz-card');
    card?.classList.add(correct ? 'ok' : 'no');
    const word = this.question.word;
    window.setTimeout(() => {
      this.root.hidden = true;
      this.root.innerHTML = '';
      this.handlers.onResult(correct, word);
    }, correct ? 420 : 620);
  }

  close(): void {
    this.root.hidden = true;
    this.root.innerHTML = '';
    this.question = null;
  }
}
