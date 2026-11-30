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
  return [
    new THREE.Vector3(-4.0, 8.6, 0),
    new THREE.Vector3(-1.4, 8.6, 0),
    new THREE.Vector3(-1.4, 5.2, 0),
    new THREE.Vector3(1.5, 5.2, 0),
    new THREE.Vector3(1.5, 2.4, 0),
    new THREE.Vector3(3.9, 2.4, 0),
  ];
}

function petVisual(defId: string): THREE.Object3D {
  const def = petDef(defId);
  const key = ASSET.pets[def.id];
  const tex = key ? getTex(key) : null;
  if (tex) {
    const g = new THREE.Group();
    const sp = spriteFromTex(tex, 1.05, 1.05);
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

function mobVisual(elite: boolean): THREE.Object3D {
  const tex = getTex(elite ? ASSET.mobElite : ASSET.mobSlime);
  if (tex) {
    const g = new THREE.Group();
    g.add(spriteFromTex(tex, elite ? 0.85 : 0.72, elite ? 0.85 : 0.72));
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
    this.baseHp = 100;
    this.baseMax = 100;
    this.candyEarned = 0;
    this.towers = [];
    this.enemies = [];
    this.slots = [];

    const ground = new THREE.Mesh(
      new THREE.PlaneGeometry(10, 12),
      new THREE.MeshStandardMaterial({ color: 0x173325, transparent: true, opacity: 0.55 }),
    );
    ground.position.set(0, 5, -0.5);
    this.root.add(ground);

    for (let i = 0; i < this.path.length - 1; i++) {
      const a = this.path[i]!;
      const b = this.path[i + 1]!;
      const mid = a.clone().add(b).multiplyScalar(0.5);
      const len = a.distanceTo(b);
      const road = new THREE.Mesh(
        new THREE.BoxGeometry(
          Math.abs(a.x - b.x) < 0.01 ? 0.7 : len,
          Math.abs(a.y - b.y) < 0.01 ? 0.7 : len,
          0.1,
        ),
        new THREE.MeshStandardMaterial({ color: 0x6b4f2a }),
      );
      road.position.copy(mid);
      this.root.add(road);
    }

    const portalTex = getTex(ASSET.portal);
    if (portalTex) {
      const gate = spriteFromTex(portalTex, 1.4, 1.4);
      gate.position.copy(this.path[0]!);
      this.root.add(gate);
    } else {
      const gate = new THREE.Mesh(
        new THREE.TorusGeometry(0.5, 0.1, 8, 20),
        new THREE.MeshStandardMaterial({ color: 0x58cc02, emissive: 0x2a8f00 }),
      );
      gate.position.copy(this.path[0]!);
      this.root.add(gate);
    }

    this.baseMesh = new THREE.Group();
    const box = new THREE.Mesh(
      new THREE.BoxGeometry(1, 1, 0.7),
      new THREE.MeshStandardMaterial({ color: 0xffd166, emissive: 0xaa7700, emissiveIntensity: 0.25 }),
    );
    this.baseMesh.add(box);
    this.baseMesh.position.copy(this.path[this.path.length - 1]!).add(new THREE.Vector3(0.15, 0, 0.1));
    this.root.add(this.baseMesh);

    const candidates = [
      [-3.1, 7.2], [-0.2, 7.2], [-2.9, 5.2], [0.2, 3.8],
      [2.9, 5.0], [2.9, 3.4], [-0.2, 2.4], [2.4, 1.2],
    ];
    const pedTex = getTex(ASSET.pedestal);
    for (const [x, y] of candidates) {
      if (pedTex) {
        const pad = spriteFromTex(pedTex, 0.95, 0.6);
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
    this.spawnLeft = 3 + this.wave * 2;
    this.spawnCd = 0.15;
    this.hooks.onToast(`第 ${this.wave}/${this.maxWaves} 波`);
  }

  private spawnEnemy(): void {
    const el = ELEMENTS[(Math.random() * ELEMENTS.length) | 0]!;
    const elite = this.wave >= 4 && Math.random() < 0.28;
    const g = new THREE.Group();
    g.add(mobVisual(elite));
    g.position.copy(this.path[0]!);
    this.root.add(g);
    const hp = (26 + this.wave * 10) * (elite ? 1.45 : 1);
    this.enemies.push({
      mesh: g,
      element: el,
      hp,
      maxHp: hp,
      speed: (1.05 + this.wave * 0.07) * (elite ? 1.2 : 1),
      dist: 0,
      slowT: 0,
      burnT: 0,
      burnDps: 0,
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

  update(dt: number): void {
    if (this.lost || this.won) return;

    if (this.running && this.spawnLeft > 0) {
      this.spawnCd -= dt;
      if (this.spawnCd <= 0) {
        this.spawnEnemy();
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
      const spd = e.speed * (e.slowT > 0 ? 0.55 : 1);
      e.dist += spd * dt;
      if (e.dist >= total) {
        this.baseHp -= 12;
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
        const dmg = st.atk * elementMul(def.element, target.element);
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

  hitTest(ndcX: number, ndcY: number, camera: THREE.Camera): { x: number; y: number } | null {
    const v = new THREE.Vector3(ndcX, ndcY, 0.5).unproject(camera);
    const dir = v.sub(camera.position).normalize();
    const t = -camera.position.z / dir.z;
    const p = camera.position.clone().add(dir.multiplyScalar(t));
    return { x: p.x, y: p.y };
  }
}
