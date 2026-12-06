import * as THREE from 'three';
import { AeClient, unlockEligible } from './api/aeClient';
import { ASSET, getUrl, preloadAll } from './assets/loadAssets';
import {
  addRandomPet,
  defaultBag,
  loadBag,
  saveBag,
  type PetInstance,
  type PlayerBag,
} from './data/inventoryStore';
import { PET_CATALOG } from './data/catalog';
import { TowerDefense } from './systems/towerDefense/TowerDefense';
import { WordQuiz } from './systems/wordGuard/WordQuiz';
import { Hud, type ScreenId } from './ui/hud';

/**
 * 塔塔守卫森林 — 单屏闯关：萌宠上塔位、波次来袭、答对单词放大招。
 * 弹珠台是另一款竖版小游戏，已从本工程入口移除（源码保留在 systems/pachinko）。
 */
export class ForestApp {
  private stage: HTMLElement;
  private bgLayer: HTMLElement;
  private renderer: THREE.WebGLRenderer;
  private scene = new THREE.Scene();
  private camera: THREE.OrthographicCamera;
  private bag: PlayerBag;
  private api = new AeClient();
  private hud!: Hud;
  private quiz!: WordQuiz;
  private screen: ScreenId = 'td';
  private td!: TowerDefense;
  private selectedPet: PetInstance | null = null;

  constructor(host: HTMLElement) {
    this.stage = document.createElement('div');
    this.stage.id = 'stage';
    host.appendChild(this.stage);

    this.bgLayer = document.createElement('div');
    this.bgLayer.id = 'bg-layer';
    this.stage.appendChild(this.bgLayer);

    this.renderer = new THREE.WebGLRenderer({ antialias: true, alpha: true });
    this.renderer.setPixelRatio(Math.min(devicePixelRatio, 2));
    this.stage.appendChild(this.renderer.domElement);

    // 正交相机：世界 x∈[-4.5,4.5]、y∈[-8,8] 与 9:16 画布一一对应，
    // 手绘背景的土路坐标可以直接当世界坐标用。
    this.camera = new THREE.OrthographicCamera(-4.5, 4.5, 8, -8, 0.1, 100);
    this.camera.position.set(0, 0, 16);
    this.camera.lookAt(0, 0, 0);

    this.scene.add(new THREE.HemisphereLight(0xb7ffd0, 0x223322, 1.1));
    const sun = new THREE.DirectionalLight(0xffffff, 0.85);
    sun.position.set(4, 12, 6);
    this.scene.add(sun);

    this.bag = loadBag();
  }

  async start(): Promise<void> {
    await preloadAll();

    this.hud = new Hud(this.stage, this.bag, {
      onScreen: (id) => this.setScreen(id),
      onPrimaryAction: () => this.primaryAction(),
      onSelectPet: (pet) => this.selectPet(pet),
      onDailyMission: () => void this.dailyMission(),
      onPractice: () => void this.practice(),
      onBoostUnlock: () => void this.boostUnlock(),
      onClaimUnlock: (c) => void this.claimUnlock(c),
      onRestart: () => this.restart(),
    });
    this.hud.setApiMode(this.api.modeLabel());
    this.hud.applyAssetIcons();
    this.hud.syncBag(this.bag);

    this.td = new TowerDefense({
      onToast: (m) => this.hud.toast(m),
      onQuiz: (kind, wave) => this.openQuiz(kind, wave),
      onWaveClear: (_w, candy) => {
        this.bag.candy += candy;
        saveBag(this.bag);
        this.hud.syncBag(this.bag);
        this.hud.toast(`波次清算 · 糖果 +${candy}`);
      },
      onDefeat: () => this.hud.toast('森林屏障被突破'),
      onVictory: async (maxWave, candy) => {
        this.bag.candy += candy;
        this.bag.maxWaveByStage[this.bag.stageId] = Math.max(
          this.bag.maxWaveByStage[this.bag.stageId] ?? 0,
          maxWave,
        );
        saveBag(this.bag);
        this.hud.syncBag(this.bag);
        this.hud.toast(`通关 · 糖果 +${candy}`);
        await this.api.postLeaderboard({
          displayName: this.bag.displayName,
          maxWave,
          stageId: this.bag.stageId,
        });
      },
      onDeploy: (pet, stageId, wave) => {
        void this.api.deployReport({
          instanceId: pet.id,
          defId: pet.defId,
          wordbookId: pet.wordbookId,
          stageId,
          wave,
        });
      },
    });
    this.td.build(this.bag.stageId);
    this.scene.add(this.td.root);

    this.quiz = new WordQuiz(this.stage, {
      onResult: (correct, word) => {
        this.td.setTimeScale(1);
        this.td.applyQuizResult(correct);
        this.hud.toast(correct ? `答对 ${word} · 全体落雷` : `答错 ${word} · 怪物加速`);
      },
    });
    this.quiz.setStage(this.bag.stageId);

    const stats = await this.api.getStats();
    this.bag.wordbookId = stats.selectedWordbookId;
    this.bag.wordbookTitle = stats.selectedWordbookTitle;
    const starter = await this.api.claimStarterPack();
    if (starter.marblesGranted) {
      this.bag.marbles = starter.marbles;
      this.hud.toast(starter.message ?? '新手礼包');
    }
    saveBag(this.bag);
    this.hud.syncBag(this.bag);

    if (!this.selectedPet && this.bag.pets[0]) this.selectPet(this.bag.pets[0]);

    this.stage.addEventListener('pointerdown', (ev) => this.onPointer(ev));
    window.addEventListener('resize', () => this.resize());
    this.resize();
    this.setScreen('td');
    await this.checkUnlock();

    let last = performance.now();
    const loop = (now: number) => {
      const dt = Math.min(0.05, (now - last) / 1000);
      last = now;
      if (this.screen === 'td') {
        this.td.update(dt);
        this.hud.syncBattle(this.td.getHud());
      }
      this.renderer.render(this.scene, this.camera);
      requestAnimationFrame(loop);
    };
    requestAnimationFrame(loop);

    if (new URLSearchParams(location.search).get('dev') === '1') {
      (window as unknown as { __forest: unknown }).__forest = this;
    }
  }

  /** 仅调试用：直接操作战斗系统做回归验证 */
  get battle(): TowerDefense {
    return this.td;
  }

  private selectPet(pet: PetInstance): void {
    this.selectedPet = pet;
    this.td.selectPet(pet);
    this.hud.renderDock(this.bag.pets, pet.id);
    this.hud.setHint('点空着的石台放置萌宠 · 同名萌宠可以重复上阵');
  }

  private openQuiz(kind: 'wave' | 'boss', wave: number): void {
    this.td.setTimeScale(0.15);
    this.quiz.open(kind, wave);
  }

  private setScreen(id: ScreenId): void {
    this.screen = id;
    this.td.root.visible = id === 'td';
    this.applyBackground(id);
    this.hud.showPanel(id);
    if (id === 'td') {
      this.hud.renderDock(this.bag.pets, this.selectedPet?.id ?? null);
      this.hud.setHint('点石台放置萌宠 · 每波开始前会出单词题');
      this.hud.setPrimaryLabel('开始下一波');
    } else {
      this.hud.setHint(id === 'learn' ? '学习进度决定萌宠与解锁' : '');
      this.hud.setPrimaryLabel('返回闯关');
    }
  }

  private applyBackground(id: ScreenId): void {
    const map: Partial<Record<ScreenId, string>> = {
      td: ASSET.bgTd,
      codex: ASSET.bgHub,
      trade: ASSET.bgHub,
      learn: ASSET.bgHub,
    };
    const base = map[id];
    const url = base ? getUrl(base) : '';
    this.stage.dataset.scene = id;
    if (url) {
      this.bgLayer.style.backgroundImage = `url('${url}')`;
      this.bgLayer.style.opacity = id === 'td' ? '0.52' : '0.6';
    } else {
      this.bgLayer.style.backgroundImage = '';
      this.bgLayer.style.opacity = '0';
    }
  }

  private primaryAction(): void {
    if (this.screen !== 'td') {
      this.setScreen('td');
      return;
    }
    if (this.quiz.active) return;
    this.td.startWave();
  }

  private onPointer(ev: PointerEvent): void {
    if (this.screen !== 'td' || this.quiz.active) return;
    const rect = this.renderer.domElement.getBoundingClientRect();
    const ndcX = ((ev.clientX - rect.left) / rect.width) * 2 - 1;
    const ndcY = -(((ev.clientY - rect.top) / rect.height) * 2 - 1);
    const hit = this.td.hitTest(ndcX, ndcY, this.camera);
    if (hit) this.td.tryPlace(hit.x, hit.y);
  }

  private resize(): void {
    const w = this.stage.clientWidth;
    const h = this.stage.clientHeight;
    this.renderer.setSize(w, h, false);
    const aspect = w / h;
    const halfH = 8;
    this.camera.left = -halfH * aspect;
    this.camera.right = halfH * aspect;
    this.camera.top = halfH;
    this.camera.bottom = -halfH;
    this.camera.updateProjectionMatrix();
  }

  private async dailyMission(): Promise<void> {
    const res = await this.api.completeDailyMission();
    if (!res.ok) {
      this.hud.toast(res.reason === 'already_claimed' ? '今日日课已领' : '失败');
      return;
    }
    this.hud.toast('日课完成');
    await this.checkUnlock();
  }

  private async practice(): Promise<void> {
    await this.api.completePractice('fsrs_review');
    this.hud.toast('练习完成');
    await this.checkUnlock();
  }

  private async boostUnlock(): Promise<void> {
    await this.api.boostUnlockMock();
    this.hud.toast('Mock：解锁条件已满足');
    await this.checkUnlock();
  }

  private async checkUnlock(): Promise<void> {
    const stats = await this.api.getStats();
    if (!unlockEligible(stats)) return;
    if (stats.unlockClaims !== this.bag.unlockClaimed) return;
    this.hud.showUnlock(
      `稳定记忆≥50 / 跟读≥30 / 阅读连签≥3 已满足 → 二选一：随机属性萌宠（绑定「${stats.selectedWordbookTitle}」）或 48 糖果`,
    );
  }

  private async claimUnlock(choice: 'pet' | 'candy'): Promise<void> {
    const res = await this.api.claimUnlock(choice);
    if (!res.ok) return;
    this.bag.unlockClaimed += 1;
    if (res.reward.type === 'candy') {
      this.bag.candy += res.reward.amount ?? 48;
      this.hud.toast(`糖果 +${res.reward.amount}`);
    } else {
      const element = res.reward.element;
      const pool = PET_CATALOG.filter((p) => !element || p.element === element);
      const def = pool[(Math.random() * pool.length) | 0] ?? PET_CATALOG[0]!;
      const inst = addRandomPet(this.bag, res.reward.wordbookId ?? this.bag.wordbookId);
      if (inst) {
        inst.defId = def.id;
        saveBag(this.bag);
        this.hud.toast(`新宠 ${def.emoji}${def.name}`);
        this.hud.renderDock(this.bag.pets, this.selectedPet?.id ?? null);
      }
    }
    saveBag(this.bag);
    this.hud.syncBag(this.bag);
    this.hud.hideUnlock();
  }

  private restart(): void {
    if (!confirm('重置本地进度？')) return;
    localStorage.removeItem('forest_vite_bag_v1');
    localStorage.removeItem('forest_vite_ae_mock_v1');
    this.bag = defaultBag();
    location.reload();
  }
}
