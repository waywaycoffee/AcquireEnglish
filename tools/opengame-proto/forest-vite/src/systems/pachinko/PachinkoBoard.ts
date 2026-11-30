/**
 * 竖向帕青哥抽奖台 — Rapier2D 物理，Three.js 只负责绘制。
 * 思路对齐 Slice Tilt：2D 仿真驱动 3D 表现；简化为单桌 + 底槽奖励。
 */
import RAPIER from '@dimforge/rapier2d-compat';
import * as THREE from 'three';

export type SlotReward =
  | { kind: 'candy'; amount: number }
  | { kind: 'shards'; amount: number };

export interface PachinkoHooks {
  onReward: (reward: SlotReward) => void;
  onNeedMarble: () => boolean;
  spendMarble: () => void;
}

const SLOTS: SlotReward[] = [
  { kind: 'candy', amount: 3 },
  { kind: 'candy', amount: 8 },
  { kind: 'shards', amount: 1 },
  { kind: 'candy', amount: 5 },
  { kind: 'candy', amount: 2 },
];

export class PachinkoBoard {
  readonly root = new THREE.Group();
  private world!: RAPIER.World;
  private ball: { body: RAPIER.RigidBody; mesh: THREE.Mesh } | null = null;
  private pegMeshes: THREE.Mesh[] = [];
  private slotMeshes: THREE.Mesh[] = [];
  private ready = false;
  private hooks: PachinkoHooks;

  constructor(hooks: PachinkoHooks) {
    this.hooks = hooks;
  }

  async init(): Promise<void> {
    await RAPIER.init();
    this.world = new RAPIER.World({ x: 0, y: -18 });
    this.buildVisualsAndColliders();
    this.ready = true;
  }

  private staticMat(color: number, emissive = 0x000000): THREE.MeshStandardMaterial {
    return new THREE.MeshStandardMaterial({
      color,
      emissive,
      emissiveIntensity: 0.2,
      roughness: 0.4,
      metalness: 0.05,
    });
  }

  private buildVisualsAndColliders(): void {
    while (this.root.children.length) this.root.remove(this.root.children[0]!);

    const back = new THREE.Mesh(new THREE.PlaneGeometry(8.2, 13), this.staticMat(0x1b3a2b));
    back.position.set(0, 4.2, -0.4);
    this.root.add(back);

    // Walls
    this.addStaticBox(-3.55, 5.4, 0.18, 10.6);
    this.addStaticBox(3.55, 5.4, 0.18, 10.6);

    // Pegs
    this.pegMeshes = [];
    for (let row = 0; row < 7; row++) {
      const cols = row % 2 === 0 ? 6 : 5;
      for (let col = 0; col < cols; col++) {
        const x = -2.8 + col * 1.15 + (row % 2 ? 0.55 : 0);
        const y = 9.2 - row * 1.05;
        const mesh = new THREE.Mesh(
          new THREE.SphereGeometry(0.16, 12, 12),
          this.staticMat(0xd8ffe0, 0x2a6b3c),
        );
        mesh.position.set(x, y, 0);
        this.root.add(mesh);
        this.pegMeshes.push(mesh);

        const body = this.world.createRigidBody(RAPIER.RigidBodyDesc.fixed().setTranslation(x, y));
        this.world.createCollider(RAPIER.ColliderDesc.ball(0.18).setRestitution(0.85), body);
      }
    }

    // Slots sensors
    this.slotMeshes = [];
    const slotW = 6.6 / SLOTS.length;
    SLOTS.forEach((slot, i) => {
      const x = -3.3 + slotW * (i + 0.5);
      const color = slot.kind === 'shards' ? 0x80ed99 : 0xffb703;
      const mesh = new THREE.Mesh(
        new THREE.BoxGeometry(slotW * 0.9, 0.65, 0.3),
        this.staticMat(color, color),
      );
      mesh.position.set(x, 0.5, 0);
      this.root.add(mesh);
      this.slotMeshes.push(mesh);

      const body = this.world.createRigidBody(RAPIER.RigidBodyDesc.fixed().setTranslation(x, 0.35));
      this.world.createCollider(
        RAPIER.ColliderDesc.cuboid((slotW * 0.42), 0.2)
          .setSensor(true)
          .setActiveEvents(RAPIER.ActiveEvents.COLLISION_EVENTS),
        body,
      );
      // stash slot index on userData via mesh only; resolve by x later
      mesh.userData.slotIndex = i;
    });

    const funnelL = this.world.createRigidBody(
      RAPIER.RigidBodyDesc.fixed().setTranslation(-2.2, 1.4).setRotation(0.4),
    );
    this.world.createCollider(RAPIER.ColliderDesc.cuboid(1.2, 0.08), funnelL);
    const funnelR = this.world.createRigidBody(
      RAPIER.RigidBodyDesc.fixed().setTranslation(2.2, 1.4).setRotation(-0.4),
    );
    this.world.createCollider(RAPIER.ColliderDesc.cuboid(1.2, 0.08), funnelR);
  }

  private addStaticBox(x: number, y: number, hx: number, hy: number): void {
    const mesh = new THREE.Mesh(
      new THREE.BoxGeometry(hx * 2, hy * 2, 0.35),
      this.staticMat(0x3d7a52),
    );
    mesh.position.set(x, y, 0);
    this.root.add(mesh);
    const body = this.world.createRigidBody(RAPIER.RigidBodyDesc.fixed().setTranslation(x, y));
    this.world.createCollider(RAPIER.ColliderDesc.cuboid(hx, hy).setRestitution(0.4), body);
  }

  shoot(): boolean {
    if (!this.ready || this.ball) return false;
    if (!this.hooks.onNeedMarble()) return false;
    this.hooks.spendMarble();

    const x = (Math.random() - 0.5) * 1.4;
    const mesh = new THREE.Mesh(
      new THREE.SphereGeometry(0.2, 16, 16),
      this.staticMat(0xffffff, 0x88aaff),
    );
    mesh.position.set(x, 10.4, 0);
    this.root.add(mesh);

    const body = this.world.createRigidBody(
      RAPIER.RigidBodyDesc.dynamic()
        .setTranslation(x, 10.4)
        .setLinearDamping(0.05)
        .setCcdEnabled(true),
    );
    this.world.createCollider(
      RAPIER.ColliderDesc.ball(0.2).setRestitution(0.55).setFriction(0.1).setDensity(1.2),
      body,
    );
    body.setLinvel({ x: (Math.random() - 0.5) * 1.2, y: -0.3 }, true);
    this.ball = { body, mesh };
    return true;
  }

  update(_dt: number): void {
    if (!this.ready) return;
    this.world.step();

    if (!this.ball) return;
    const t = this.ball.body.translation();
    this.ball.mesh.position.set(t.x, t.y, 0);

    // peg punch feedback
    for (const peg of this.pegMeshes) {
      const d = Math.hypot(peg.position.x - t.x, peg.position.y - t.y);
      peg.scale.setScalar(d < 0.35 ? 1.25 : 1);
    }

    if (t.y < 0.85) {
      let best = 0;
      let bestD = Infinity;
      this.slotMeshes.forEach((m, i) => {
        const d = Math.abs(m.position.x - t.x);
        if (d < bestD) {
          bestD = d;
          best = i;
        }
      });
      const reward = SLOTS[best]!;
      this.slotMeshes[best]!.scale.set(1.15, 1.15, 1.15);
      setTimeout(() => this.slotMeshes[best]?.scale.set(1, 1, 1), 200);
      this.root.remove(this.ball.mesh);
      this.world.removeRigidBody(this.ball.body);
      this.ball = null;
      this.hooks.onReward(reward);
    }
  }

  dispose(): void {
    this.world?.free();
  }
}
