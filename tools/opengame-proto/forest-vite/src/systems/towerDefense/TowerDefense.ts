/**
 * 俯视竖版属性塔防 — 骨架参考 dorianbayart/TowerDefenseGame
 *（波次 / 放置 / 塔开火 / 基地血量），改造为宠物塔 + 五属性克制。
 * 战斗过程纯游玩，无答题弹窗。豆包立绘经 loadAssets 注入 Sprite。
 */
import * as THREE from 'three';
import {
  elementMul,
  petDef,
  statsAtLevel,
  type ElementId,
} from '../../data/catalog';
import type { PetInstance } from '../../data/inventoryStore';
import { ASSET, getTex, spriteFromTex } from '../../assets/loadAssets';

export interface TdHooks {
  onToast: (msg: string) => void;
  /** 进入答題：kind=boss 时为章节首领波 */
  onQuiz: (kind: 'wave' | 'boss', wave: number) => void;
  onWaveClear: (wave: number, candy: number) => void;
  onDefeat: () => void;
  onVictory: (maxWave: number, candy: number) => void;
  onDeploy: (pet: PetInstance, stageId: number, wave: number) => void;
}

interface Enemy {
  mesh: THREE.Group;
  element: ElementId;
  hp: number;
  maxHp: number;
  speed: number;
  dist: number;
  slowT: number;
  burnT: number;
  burnDps: number;
  boss?: boolean;
  /** 垂直于路面的横向偏移，避免同速怪叠在一起 */
  lane: number;
  dead?: boolean;
}

interface Tower {
  pet: PetInstance;
  mesh: THREE.Group;
  x: number;
  y: number;
  cd: number;
}

interface Slot {
  x: number;
  y: number;
  occupied: boolean;
  mesh: THREE.Object3D;
}

const ELEMENTS: ElementId[] = ['fire', 'water', 'grass', 'rock', 'elec'];
const EL_COLOR: Record<ElementId, number> = {
  fire: 0xff8a65,
  water: 0x81d4fa,
  grass: 0xa5d6a7,
  rock: 0xffcc80,
  elec: 0xfff59d,
};

function pathPoints(): THREE.Vector3[] {
  // 与 wg-td-bg 手绘土路对齐（世界坐标：x∈[-4.5,4.5]，y∈[-8,8]）
  return [
    new THREE.Vector3(1.1, -8.0, 0),
    new THREE.Vector3(0.45, -5.1, 0),
    new THREE.Vector3(0.9, -2.6, 0),
    new THREE.Vector3(0.0, -0.3, 0),
    new THREE.Vector3(-0.55, 1.9, 0),
    new THREE.Vector3(-0.36, 4.5, 0),
  ];
}

function petVisual(defId: string): THREE.Object3D {
  const def = petDef(defId);
  const key = ASSET.pets[def.id];
  const tex = key ? getTex(key) : null;
  if (tex) {
    const g = new THREE.Group();
    const sp = spriteFromTex(tex, 1.55, 1.55);
    sp.position.y = 0.2;
    g.add(sp);
    return g;
  }
  return new THREE.Mesh(
    new THREE.CapsuleGeometry(0.26, 0.28, 4, 8),
    new THREE.MeshStandardMaterial({
      color: EL_COLOR[def.element],
      emissive: EL_COLOR[def.element],
      emissiveIntensity: 0.2,
    }),
  );
}

function mobVisual(elite: boolean, boss = false): THREE.Object3D {
  const base = boss ? ASSET.mobBoss : elite ? ASSET.mobElite : ASSET.mobSlime;
  const tex = getTex(base);
  if (tex) {
    const g = new THREE.Group();
    const size = boss ? 2.6 : elite ? 1.3 : 1.05;
    g.add(spriteFromTex(tex, size, size));
    return g;
  }
  return new THREE.Mesh(
    new THREE.SphereGeometry(elite ? 0.34 : 0.28, 12, 12),
    new THREE.MeshStandardMaterial({
      color: elite ? 0xce93d8 : EL_COLOR.grass,
      emissive: elite ? 0xce93d8 : EL_COLOR.grass,
      emissiveIntensity: 0.15,
    }),
  );
}

export class TowerDefense {
  readonly root = new THREE.Group();
  private hooks: TdHooks;
  private path: THREE.Vector3[] = [];
  private slots: Slot[] = [];
  private towers: Tower[] = [];
  private enemies: Enemy[] = [];
  private projectiles: { mesh: THREE.Mesh; target: Enemy; speed: number; dmg: number; skill: string }[] = [];
  private wave = 0;
  private maxWaves = 5;
  private spawnLeft = 0;
  private spawnCd = 0;
  private running = false;
  private won = false;
  private lost = false;
  private baseHp = 100;
  private baseMax = 100;
  private baseMesh!: THREE.Group;
  private selected: PetInstance | null = null;
  private stageId = 1;
  private candyEarned = 0;
  /** 答题期间由外部压低，避免边答题边掉血 */
  private timeScale = 1;
  private buffAtk = 1;
  private buffT = 0;
  private rageT = 0;
  private bossSpawned = false;

  constructor(hooks: TdHooks) {
    this.hooks = hooks;
  }

  build(stageId = 1): void {
    this.stageId = stageId;
    this.clear();
    this.path = pathPoints();
    this.wave = 0;
    this.spawnLeft = 0;
    this.running = false;
    this.won = false;
    this.lost = false;
    this.bossSpawned = false;
    this.baseHp = 100;
    this.baseMax = 100;
    this.candyEarned = 0;
    this.timeScale = 1;
    this.buffAtk = 1;
    this.buffT = 0;
    this.rageT = 0;
    this.towers = [];
    this.enemies = [];
    this.slots = [];

    // 背景是手绘土路，这里不再画 3D 路面，只保留塔基与终点
    const portalTex = getTex(ASSET.portal);
    this.baseMesh = new THREE.Group();
    if (portalTex) {
      const gate = spriteFromTex(portalTex, 2.4, 2.4);
      gate.position.set(0, 0, 0.1);
      this.baseMesh.add(gate);
    } else {
      const box = new THREE.Mesh(
        new THREE.BoxGeometry(1, 1, 0.7),
        new THREE.MeshStandardMaterial({ color: 0xffd166, emissive: 0xaa7700, emissiveIntensity: 0.25 }),
      );
      this.baseMesh.add(box);
    }
    this.baseMesh.position.copy(this.path[this.path.length - 1]!);
    this.root.add(this.baseMesh);

    const candidates = [
      [-3.5, -5.4], [-2.9, -3.0], [-3.2, -0.4], [-2.4, 2.2],
      [3.4, -6.2], [2.9, -3.9], [3.2, -1.4], [2.5, 1.4],
    ];
    const pedTex = getTex(ASSET.pedestal);
    for (const [x, y] of candidates) {
      if (pedTex) {
        const pad = spriteFromTex(pedTex, 1.35, 0.85);
        pad.position.set(x!, y!, 0.02);
        this.root.add(pad);
        this.slots.push({ x: x!, y: y!, occupied: false, mesh: pad });
      } else {
        const pad = new THREE.Mesh(
          new THREE.CylinderGeometry(0.4, 0.4, 0.1, 14),
          new THREE.MeshStandardMaterial({ color: 0x2a4a36 }),
        );
        pad.rotation.x = Math.PI / 2;
        pad.position.set(x!, y!, 0);
        this.root.add(pad);
        this.slots.push({ x: x!, y: y!, occupied: false, mesh: pad });
      }
    }
  }

  private clear(): void {
    while (this.root.children.length) this.root.remove(this.root.children[0]!);
  }

  selectPet(pet: PetInstance | null): void {
    this.selected = pet;
  }

  /** 仅调试：清空当前波，便于快速跳到指定波次 */
  debugClearWave(): void {
    for (const e of this.enemies) {
      this.root.remove(e.mesh);
      e.dead = true;
    }
    this.enemies = [];
    this.spawnLeft = 0;
    this.running = false;
  }

  setTimeScale(v: number): void {
    this.timeScale = v;
  }

  /** 答题结算：答对全场落雷并短暂提升攻速，答错怪物加速，不直接扣血。 */
  applyQuizResult(correct: boolean): void {
    if (correct) {
      for (const e of this.enemies) {
        e.hp -= e.maxHp * 0.35;
        e.slowT = Math.max(e.slowT, 2.5);
      }
      this.buffAtk = 1.3;
      this.buffT = 12;
    } else {
      this.rageT = 6;
    }
  }

  tryPlace(worldX: number, worldY: number): boolean {
    if (!this.selected || this.lost || this.won) return false;
    let best: Slot | null = null;
    let bestD = 0.65;
    for (const s of this.slots) {
      if (s.occupied) continue;
      const d = Math.hypot(s.x - worldX, s.y - worldY);
      if (d < bestD) {
        bestD = d;
        best = s;
      }
    }
    if (!best) return false;

    const def = petDef(this.selected.defId);
    const g = new THREE.Group();
    g.add(petVisual(this.selected.defId));
    g.position.set(best.x, best.y, 0.35);
    this.root.add(g);
    best.occupied = true;
    this.towers.push({ pet: this.selected, mesh: g, x: best.x, y: best.y, cd: 0 });
    this.hooks.onDeploy(this.selected, this.stageId, this.wave);
    this.hooks.onToast(`${def.emoji}${def.name} 上阵`);
    return true;
  }

  startWave(): void {
    if (this.lost || this.won) return;
    if (this.spawnLeft > 0 || this.enemies.length > 0) {
      this.hooks.onToast('本波进行中');
      return;
    }
    if (this.wave >= this.maxWaves) {
      this.finishVictory();
      return;
    }
    this.wave += 1;
    this.running = true;
    const boss = this.wave === 3 || this.wave === 5;
    this.spawnLeft = 3 + this.wave * 2 + (boss ? 1 : 0);
    this.spawnCd = 0.15;
    this.hooks.onToast(boss ? `第 ${this.wave} 波 · 首领来袭` : `第 ${this.wave}/${this.maxWaves} 波`);
    if (this.wave === 1 || boss || this.wave === 2 || this.wave === 4) {
      this.hooks.onQuiz(boss ? 'boss' : 'wave', this.wave);
    }
  }

  private spawnEnemy(boss = false): void {
    const el = ELEMENTS[(Math.random() * ELEMENTS.length) | 0]!;
    const elite = !boss && this.wave >= 4 && Math.random() < 0.28;
    const g = new THREE.Group();
    g.add(mobVisual(elite, boss));
    g.position.copy(this.path[0]!);
    this.root.add(g);
    const hp = (26 + this.wave * 10) * (boss ? 6.2 : elite ? 1.45 : 1);
    this.enemies.push({
      mesh: g,
      element: el,
      hp,
      maxHp: hp,
      speed: (1.05 + this.wave * 0.07) * (boss ? 0.72 : elite ? 1.2 : 1),
      dist: 0,
      slowT: 0,
      burnT: 0,
      burnDps: 0,
      boss,
      lane: boss ? 0 : (Math.random() - 0.5) * 0.8,
    });
  }

  getHud(): { wave: number; maxWaves: number; baseHp: number; baseMax: number; enemies: number } {
    return {
      wave: this.wave,
      maxWaves: this.maxWaves,
      baseHp: this.baseHp,
      baseMax: this.baseMax,
      enemies: this.enemies.length + this.spawnLeft,
    };
  }

  update(rawDt: number): void {
    if (this.lost || this.won) return;
    const dt = rawDt * this.timeScale;
    if (this.buffT > 0) this.buffT -= dt;
    if (this.rageT > 0) this.rageT -= dt;

    if (this.running && this.spawnLeft > 0) {
      this.spawnCd -= dt;
      if (this.spawnCd <= 0) {
        const bossNext = (this.wave === 3 || this.wave === 5) && !this.bossSpawned;
        this.spawnEnemy(bossNext);
        if (bossNext) this.bossSpawned = true;
        this.spawnLeft -= 1;
        this.spawnCd = 0.75;
      }
    }

    const segs: { a: THREE.Vector3; b: THREE.Vector3; len: number; start: number }[] = [];
    let total = 0;
    for (let i = 0; i < this.path.length - 1; i++) {
      const a = this.path[i]!;
      const b = this.path[i + 1]!;
      const len = a.distanceTo(b);
      segs.push({ a, b, len, start: total });
      total += len;
    }

    for (const e of this.enemies) {
      if (e.slowT > 0) e.slowT -= dt;
      if (e.burnT > 0) {
        e.burnT -= dt;
        e.hp -= e.burnDps * dt;
      }
      const spd = e.speed * (e.slowT > 0 ? 0.55 : 1) * (this.rageT > 0 ? 1.35 : 1);
      e.dist += spd * dt;
      if (e.dist >= total) {
        this.baseHp -= 6;
        this.root.remove(e.mesh);
        e.dead = true;
        if (this.baseHp <= 0) {
          this.baseHp = 0;
          this.lost = true;
          this.hooks.onDefeat();
        }
        continue;
      }
      let seg = segs[segs.length - 1]!;
      for (const s of segs) {
        if (e.dist >= s.start && e.dist <= s.start + s.len) {
          seg = s;
          break;
        }
      }
      const t = Math.min(1, Math.max(0, (e.dist - seg.start) / seg.len));
      e.mesh.position.lerpVectors(seg.a, seg.b, t);
      const nx = -(seg.b.y - seg.a.y) / seg.len;
      const ny = (seg.b.x - seg.a.x) / seg.len;
      e.mesh.position.x += nx * e.lane;
      e.mesh.position.y += ny * e.lane;
    }

    for (const e of [...this.enemies]) {
      if (e.hp <= 0 && !e.dead) {
        e.dead = true;
        this.root.remove(e.mesh);
        this.candyEarned += 1;
      }
    }
    this.enemies = this.enemies.filter((e) => !e.dead);

    for (const tw of this.towers) {
      tw.cd -= dt;
      const def = petDef(tw.pet.defId);
      const st = statsAtLevel(def, tw.pet.level);
      let target: Enemy | null = null;
      let best = Infinity;
      for (const e of this.enemies) {
        const d = Math.hypot(e.mesh.position.x - tw.x, e.mesh.position.y - tw.y);
        if (d <= st.range && d < best) {
          best = d;
          target = e;
        }
      }
      if (target && tw.cd <= 0) {
        tw.cd = 1 / Math.max(0.4, st.aspd);
        const dmg = st.atk * elementMul(def.element, target.element) *
          (this.buffT > 0 ? this.buffAtk : 1);
        const bolt = new THREE.Mesh(
          new THREE.SphereGeometry(0.09, 8, 8),
          new THREE.MeshStandardMaterial({ color: EL_COLOR[def.element] }),
        );
        bolt.position.set(tw.x, tw.y, 0.5);
        this.root.add(bolt);
        this.projectiles.push({
          mesh: bolt,
          target,
          speed: 7,
          dmg,
          skill: def.skill,
        });
      }
    }

    for (const p of this.projectiles) {
      if (p.target.dead || p.target.hp <= 0) {
        this.root.remove(p.mesh);
        p.target.dead = true;
        continue;
      }
      const tp = p.target.mesh.position;
      const dir = new THREE.Vector3().subVectors(tp, p.mesh.position);
      const dist = dir.length();
      if (dist < 0.22) {
        p.target.hp -= p.dmg;
        if (p.skill === 'slow') p.target.slowT = 1.5;
        if (p.skill === 'burn') {
          p.target.burnT = 2;
          p.target.burnDps = 5 + p.dmg * 0.08;
        }
        this.root.remove(p.mesh);
        (p as { done?: boolean }).done = true;
      } else {
        dir.multiplyScalar((p.speed * dt) / dist);
        p.mesh.position.add(dir);
      }
    }
    this.projectiles = this.projectiles.filter((p) => !(p as { done?: boolean }).done);

    this.baseMesh.scale.setScalar(0.85 + 0.15 * (this.baseHp / this.baseMax));

    if (this.running && this.spawnLeft <= 0 && this.enemies.length === 0) {
      this.running = false;
      const bonus = 4 + this.wave * 2;
      this.candyEarned += bonus;
      this.hooks.onWaveClear(this.wave, bonus);
      if (this.wave >= this.maxWaves) this.finishVictory();
    }
  }

  private finishVictory(): void {
    if (this.won) return;
    this.won = true;
    this.hooks.onVictory(this.wave, this.candyEarned);
  }

  hitTest(ndcX: number, ndcY: number, _camera: THREE.Camera): { x: number; y: number } | null {
    // 正交相机：NDC 直接线性映射到世界平面
    return { x: ndcX * 4.5, y: ndcY * 8 };
  }
}
