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
import { PachinkoBoard } from './systems/pachinko/PachinkoBoard';
import { TowerDefense } from './systems/towerDefense/TowerDefense';
import { Hud, type ScreenId } from './ui/hud';

export class ForestApp {
  private stage: HTMLElement;
  private bgLayer: HTMLElement;
  private renderer: THREE.WebGLRenderer;
  private scene = new THREE.Scene();
  private camera: THREE.PerspectiveCamera;
  private bag: PlayerBag;
  private api = new AeClient();
  private hud!: Hud;
  private screen: ScreenId = 'pachinko';
  private pachinko!: PachinkoBoard;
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

    this.camera = new THREE.PerspectiveCamera(42, 9 / 16, 0.1, 100);
    this.camera.position.set(0, 10.5, 16);
    this.camera.lookAt(0, 3.2, 0);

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
      onSelectPet: (pet) => {
        this.selectedPet = pet;
        this.td.selectPet(pet);
      },
      onDailyMission: () => void this.dailyMission(),
      onPractice: () => void this.practice(),
      onBoostUnlock: () => void this.boostUnlock(),
      onClaimUnlock: (c) => void this.claimUnlock(c),
      onRestart: () => this.restart(),
    });
    this.hud.setApiMode(this.api.modeLabel());
    this.hud.applyAssetIcons();
    this.hud.syncBag(this.bag);

    this.pachinko = new PachinkoBoard({
      onNeedMarble: () => this.bag.marbles > 0,
      spendMarble: () => {
        this.bag.marbles -= 1;
        saveBag(this.bag);
        this.hud.syncBag(this.bag);
      },
      onReward: (r) => {
        if (r.kind === 'candy') {
          this.bag.candy += r.amount;
          this.hud.toast(`糖果 +${r.amount}`);
        } else {
          this.bag.shards += r.amount;
          this.hud.toast(`碎片 +${r.amount}`);
        }
        saveBag(this.bag);
        this.hud.syncBag(this.bag);
      },
    });
    await this.pachinko.init();
    this.scene.add(this.pachinko.root);

    this.td = new TowerDefense({
      onToast: (m) => this.hud.toast(m),
      onWaveClear: (_w, candy) => {
        this.bag.candy += candy;
        saveBag(this.bag);
        this.hud.syncBag(this.bag);
        this.hud.toast(`波次清算 · 糖果 +${candy}`);
      },
      onDefeat: () => this.hud.toast('基地失守'),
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
    // rebuild after textures are warm so portal/pedestal/pet sprites resolve
    this.td.build(this.bag.stageId);
    this.td.root.visible = false;
    this.scene.add(this.td.root);

    // sync marbles from AE + starter pack
    const stats = await this.api.getStats();
    this.bag.wordbookId = stats.selectedWordbookId;
    this.bag.wordbookTitle = stats.selectedWordbookTitle;
    const starter = await this.api.claimStarterPack();
    if (starter.marblesGranted) {
      this.bag.marbles = starter.marbles;
      this.hud.toast(starter.message ?? '新手礼包');
    } else {
      this.bag.marbles = Math.max(this.bag.marbles, stats.marbles);
    }
    saveBag(this.bag);
    this.hud.syncBag(this.bag);

    if (!this.selectedPet && this.bag.pets[0]) {
      this.selectedPet = this.bag.pets[0];
      this.td.selectPet(this.selectedPet);
    }

    this.stage.addEventListener('pointerdown', (ev) => this.onPointer(ev));
    window.addEventListener('resize', () => this.resize());
    this.resize();
    this.setScreen('pachinko');
    await this.checkUnlock();

    let last = performance.now();
    const loop = (now: number) => {
      const dt = Math.min(0.05, (now - last) / 1000);
      last = now;
      if (this.screen === 'pachinko') this.pachinko.update(dt);
      if (this.screen === 'td') this.td.update(dt);
      this.renderer.render(this.scene, this.camera);
      requestAnimationFrame(loop);
    };
    requestAnimationFrame(loop);
  }

  private setScreen(id: ScreenId): void {
    this.screen = id;
    this.pachinko.root.visible = id === 'pachinko';
    this.td.root.visible = id === 'td';
    this.applyBackground(id);
    this.hud.setModeLabel(
      { pachinko: '弹珠台', td: '塔防', codex: '图鉴', trade: '交易', learn: '学习' }[id],
    );
    this.hud.showPanel(id);
    this.hud.setHint(
      id === 'pachinko'
        ? 'Rapier2D 弹珠台 · 学习产弹珠 · 抽奖得糖果/碎片'
        : id === 'td'
          ? '点空位放置已选萌宠 · 下一波进攻 · 战斗无答题'
          : id === 'learn'
            ? '日课完成保底 +1 弹珠；塔防不耗弹珠'
            : '',
    );
  }

  private applyBackground(id: ScreenId): void {
    const map: Partial<Record<ScreenId, string>> = {
      pachinko: ASSET.bgPachinko,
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
      this.bgLayer.style.opacity = id === 'td' ? '0.52' : id === 'pachinko' ? '0.58' : '0.6';
    } else {
      this.bgLayer.style.backgroundImage = '';
      this.bgLayer.style.opacity = '0';
    }
  }

  private primaryAction(): void {
    if (this.screen === 'pachinko') {
      if (!this.pachinko.shoot()) this.hud.toast('弹珠不足 · 去学习或先打塔防');
    } else if (this.screen === 'td') {
      this.td.startWave();
    }
  }

  private onPointer(ev: PointerEvent): void {
    if (this.screen !== 'td') {
      if (this.screen === 'pachinko') this.pachinko.shoot();
      return;
    }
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
    this.camera.aspect = w / h;
    this.camera.updateProjectionMatrix();
  }

  private async dailyMission(): Promise<void> {
    const res = await this.api.completeDailyMission();
    if (!res.ok) {
      this.hud.toast(res.reason === 'already_claimed' ? '今日日课已领' : '失败');
      return;
    }
    this.bag.marbles = res.marbles;
    saveBag(this.bag);
    this.hud.syncBag(this.bag);
    this.hud.toast('日课完成 · 弹珠 +1');
  }

  private async practice(): Promise<void> {
    const res = await this.api.completePractice('fsrs_review');
    this.bag.marbles = res.marbles;
    saveBag(this.bag);
    this.hud.syncBag(this.bag);
    this.hud.toast(`练习完成 · 弹珠 +${res.marblesGranted}`);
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
