import * as THREE from 'three';

/** 森林守卫 · 纯白双模块原型（弹珠台 + 属性塔防） */

const ELEMENTS = ['fire', 'water', 'grass', 'rock', 'elec'];
const EL_CN = { fire: '火', water: '水', grass: '草', rock: '岩', elec: '电' };
const EL_COLOR = {
  fire: 0xff6b35, water: 0x4cc9f0, grass: 0x80ed99, rock: 0xc9a66b, elec: 0xffe66d,
};
/** 火克草，草克岩，岩克电，电克水，水克火 */
const BEATS = { fire: 'grass', grass: 'rock', rock: 'elec', elec: 'water', water: 'fire' };

const PET_DEFS = [
  { id: 'sparkFrog', name: '焰蛙', emoji: '🐸', element: 'fire', skill: 'burn', blurb: '持续灼烧' },
  { id: 'dewMush', name: '露菇', emoji: '🍄', element: 'water', skill: 'slow', blurb: '减速溅射' },
  { id: 'leafCat', name: '叶猫', emoji: '🐱', element: 'grass', skill: 'heal', blurb: '治疗友军' },
  { id: 'pebbleBug', name: '石虫', emoji: '🐛', element: 'rock', skill: 'slow', blurb: '沉重减速' },
  { id: 'voltPup', name: '电犬', emoji: '🐶', element: 'elec', skill: 'burn', blurb: '感电灼伤' },
];

const SAVE_KEY = 'forest_white_proto_v1';

function clamp(v, a, b) { return Math.max(a, Math.min(b, v)); }
function rand(a, b) { return a + Math.random() * (b - a); }
function pick(arr) { return arr[(Math.random() * arr.length) | 0]; }

function defaultState() {
  return {
    candy: 20,
    marbles: 5,
    marblesMax: 5,
    marbleRegen: 0,
    pets: {
      sparkFrog: { owned: true, level: 1 },
    },
  };
}

function loadState() {
  try {
    const raw = localStorage.getItem(SAVE_KEY);
    if (!raw) return defaultState();
    return { ...defaultState(), ...JSON.parse(raw) };
  } catch {
    return defaultState();
  }
}

function saveState(s) {
  localStorage.setItem(SAVE_KEY, JSON.stringify(s));
}

function petAtk(level) { return 12 + level * 6; }
function petHp(level) { return 40 + level * 18; }
function upgradeCost(level) { return 8 + level * 7; }

const wrap = document.getElementById('stage-wrap');
const canvas = document.getElementById('c');
const elCandy = document.getElementById('candy');
const elMarbles = document.getElementById('marbles');
const elMarblesMax = document.getElementById('marblesMax');
const elMode = document.getElementById('modePill');
const elHint = document.getElementById('hint');
const elToast = document.getElementById('toast');
const panelCodex = document.getElementById('panelCodex');
const codexList = document.getElementById('codexList');
const tdBar = document.getElementById('td-bar');

const btnPachinko = document.getElementById('btnPachinko');
const btnTd = document.getElementById('btnTd');
const btnCodex = document.getElementById('btnCodex');
const btnShoot = document.getElementById('btnShoot');
const btnRestart = document.getElementById('btnRestart');

let state = loadState();
let mode = 'pachinko'; // pachinko | td | codex
let toastT = 0;

const renderer = new THREE.WebGLRenderer({ canvas, antialias: true, alpha: true });
renderer.setPixelRatio(Math.min(devicePixelRatio, 2));
const scene = new THREE.Scene();
const camera = new THREE.PerspectiveCamera(42, 9 / 16, 0.1, 100);
camera.position.set(0, 10.5, 16);
camera.lookAt(0, 3.2, 0);

const hemi = new THREE.HemisphereLight(0xb7ffd0, 0x223322, 1.1);
scene.add(hemi);
const sun = new THREE.DirectionalLight(0xffffff, 0.85);
sun.position.set(4, 12, 6);
scene.add(sun);

const rootPachinko = new THREE.Group();
const rootTd = new THREE.Group();
scene.add(rootPachinko);
scene.add(rootTd);
rootTd.visible = false;

function toast(msg) {
  elToast.textContent = msg;
  elToast.classList.add('show');
  toastT = 1.2;
}

function refreshHud() {
  elCandy.textContent = String(state.candy | 0);
  elMarbles.textContent = String(state.marbles | 0);
  elMarblesMax.textContent = String(state.marblesMax | 0);
  elMode.textContent = mode === 'pachinko' ? '弹珠台' : mode === 'td' ? '塔防' : '图鉴';
  btnShoot.disabled = mode !== 'pachinko' || state.marbles <= 0 || !!pachinko.marble;
  btnShoot.textContent = mode === 'pachinko' ? '发射' : mode === 'td' ? '下一波' : '—';
  elHint.textContent = mode === 'pachinko'
    ? '点击屏幕或按「发射」投弹珠 · 落入底部槽得奖励'
    : mode === 'td'
      ? '先选底部萌宠，再点路径旁空位放置 · 守住右侧基地'
      : '用糖果升级萌宠，收集更多属性单位';
  saveState(state);
}

/* ---------------- Pachinko ---------------- */
const pachinko = {
  pegs: [],
  slots: [],
  marble: null,
  boardW: 7.2,
  boardH: 11.5,
};

function makeMat(color, emissive = 0x000000) {
  return new THREE.MeshStandardMaterial({
    color, emissive, emissiveIntensity: 0.25, roughness: 0.35, metalness: 0.05,
  });
}

function buildPachinko() {
  while (rootPachinko.children.length) rootPachinko.remove(rootPachinko.children[0]);
  pachinko.pegs = [];
  pachinko.slots = [];

  const back = new THREE.Mesh(
    new THREE.PlaneGeometry(8.2, 13),
    makeMat(0x1b3a2b),
  );
  back.position.set(0, 4.2, -0.4);
  rootPachinko.add(back);

  const frame = new THREE.Mesh(
    new THREE.BoxGeometry(8.4, 13.2, 0.35),
    makeMat(0x2f5a40),
  );
  frame.position.set(0, 4.2, -0.55);
  rootPachinko.add(frame);

  // Pegs
  for (let row = 0; row < 7; row++) {
    const cols = row % 2 === 0 ? 6 : 5;
    for (let col = 0; col < cols; col++) {
      const x = -2.8 + col * 1.15 + (row % 2 ? 0.55 : 0);
      const y = 9.2 - row * 1.05;
      const peg = new THREE.Mesh(
        new THREE.SphereGeometry(0.18, 12, 12),
        makeMat(0xd8ffe0, 0x2a6b3c),
      );
      peg.position.set(x, y, 0);
      rootPachinko.add(peg);
      pachinko.pegs.push({ x, y, r: 0.22 });
    }
  }

  // Side walls as segments
  pachinko.walls = [
    { x1: -3.5, y1: 0.2, x2: -3.5, y2: 10.6 },
    { x1: 3.5, y1: 0.2, x2: 3.5, y2: 10.6 },
  ];

  const wallGeo = new THREE.BoxGeometry(0.18, 10.6, 0.4);
  const left = new THREE.Mesh(wallGeo, makeMat(0x3d7a52));
  left.position.set(-3.5, 5.4, 0);
  const right = left.clone();
  right.position.x = 3.5;
  rootPachinko.add(left, right);

  // Reward slots
  const rewards = [
    { label: '🍬×3', kind: 'candy', amount: 3, color: 0xffb703 },
    { label: '🍬×8', kind: 'candy', amount: 8, color: 0xff9f1c },
    { label: '随机宠', kind: 'pet', amount: 1, color: 0x80ed99 },
    { label: '🍬×5', kind: 'candy', amount: 5, color: 0xffd166 },
    { label: '🍬×2', kind: 'candy', amount: 2, color: 0xe9c46a },
  ];
  const slotW = 6.6 / rewards.length;
  rewards.forEach((r, i) => {
    const x = -3.3 + slotW * (i + 0.5);
    const mesh = new THREE.Mesh(
      new THREE.BoxGeometry(slotW * 0.92, 0.7, 0.35),
      makeMat(r.color, r.color),
    );
    mesh.position.set(x, 0.55, 0);
    rootPachinko.add(mesh);
    pachinko.slots.push({ x, w: slotW * 0.92, ...r });
  });

  const label = new THREE.Mesh(
    new THREE.CylinderGeometry(0.35, 0.45, 0.25, 16),
    makeMat(0x58cc02, 0x2f8f00),
  );
  label.position.set(0, 10.7, 0.1);
  rootPachinko.add(label);
}

function spawnMarble() {
  if (state.marbles <= 0 || pachinko.marble) return;
  state.marbles -= 1;
  const ball = new THREE.Mesh(
    new THREE.SphereGeometry(0.22, 16, 16),
    makeMat(0xffffff, 0x88aaff),
  );
  const x = rand(-0.8, 0.8);
  ball.position.set(x, 10.35, 0);
  rootPachinko.add(ball);
  pachinko.marble = {
    mesh: ball,
    x, y: 10.35,
    vx: rand(-0.6, 0.6),
    vy: -0.2,
    r: 0.22,
  };
  refreshHud();
}

function resolvePeg(m, peg) {
  const dx = m.x - peg.x;
  const dy = m.y - peg.y;
  const dist = Math.hypot(dx, dy) || 0.0001;
  const min = m.r + peg.r;
  if (dist >= min) return;
  const nx = dx / dist;
  const ny = dy / dist;
  const overlap = min - dist;
  m.x += nx * overlap;
  m.y += ny * overlap;
  const vn = m.vx * nx + m.vy * ny;
  if (vn < 0) {
    m.vx -= 1.7 * vn * nx;
    m.vy -= 1.7 * vn * ny;
  }
  m.vx += rand(-0.4, 0.4);
}

function grantReward(slot) {
  if (slot.kind === 'candy') {
    state.candy += slot.amount;
    toast(`获得糖果 +${slot.amount}`);
  } else {
    const locked = PET_DEFS.filter((p) => !state.pets[p.id]?.owned);
    if (locked.length === 0) {
      state.candy += 12;
      toast('图鉴已满 · 糖果 +12');
    } else {
      const p = pick(locked);
      state.pets[p.id] = { owned: true, level: 1 };
      toast(`解锁萌宠 ${p.emoji} ${p.name}`);
    }
  }
  refreshHud();
  renderCodex();
}

function updatePachinko(dt) {
  const m = pachinko.marble;
  if (!m) return;
  m.vy -= 14 * dt;
  m.vx *= 0.998;
  m.x += m.vx * dt;
  m.y += m.vy * dt;

  if (m.x - m.r < -3.5) { m.x = -3.5 + m.r; m.vx = Math.abs(m.vx) * 0.7; }
  if (m.x + m.r > 3.5) { m.x = 3.5 - m.r; m.vx = -Math.abs(m.vx) * 0.7; }

  for (const peg of pachinko.pegs) resolvePeg(m, peg);

  m.mesh.position.set(m.x, m.y, 0);

  if (m.y < 0.95) {
    let hit = pachinko.slots[0];
    let best = Infinity;
    for (const s of pachinko.slots) {
      const d = Math.abs(m.x - s.x);
      if (d < best) { best = d; hit = s; }
    }
    rootPachinko.remove(m.mesh);
    pachinko.marble = null;
    grantReward(hit);
    refreshHud();
  }
}

/* ---------------- Tower Defense ---------------- */
const td = {
  path: [],
  towers: [],
  enemies: [],
  projectiles: [],
  baseHp: 100,
  baseMax: 100,
  wave: 0,
  maxWaves: 5,
  spawnLeft: 0,
  spawnCd: 0,
  selectedPetId: null,
  running: false,
  won: false,
  lost: false,
  slots: [],
  baseMesh: null,
  hpSprite: null,
};

function pathPoints() {
  return [
    new THREE.Vector3(-4.2, 8.5, 0),
    new THREE.Vector3(-1.5, 8.5, 0),
    new THREE.Vector3(-1.5, 5.2, 0),
    new THREE.Vector3(1.6, 5.2, 0),
    new THREE.Vector3(1.6, 2.4, 0),
    new THREE.Vector3(4.0, 2.4, 0),
  ];
}

function buildTd() {
  while (rootTd.children.length) rootTd.remove(rootTd.children[0]);
  td.towers = [];
  td.enemies = [];
  td.projectiles = [];
  td.path = pathPoints();
  td.baseHp = 100;
  td.baseMax = 100;
  td.wave = 0;
  td.spawnLeft = 0;
  td.running = false;
  td.won = false;
  td.lost = false;
  td.slots = [];

  const ground = new THREE.Mesh(
    new THREE.PlaneGeometry(10, 12),
    makeMat(0x173325),
  );
  ground.position.set(0, 5, -0.5);
  rootTd.add(ground);

  // Path ribbon
  for (let i = 0; i < td.path.length - 1; i++) {
    const a = td.path[i];
    const b = td.path[i + 1];
    const mid = a.clone().add(b).multiplyScalar(0.5);
    const len = a.distanceTo(b);
    const road = new THREE.Mesh(
      new THREE.BoxGeometry(Math.abs(a.x - b.x) < 0.01 ? 0.7 : len, Math.abs(a.y - b.y) < 0.01 ? 0.7 : len, 0.12),
      makeMat(0x6b4f2a),
    );
    road.position.copy(mid);
    rootTd.add(road);
  }

  const gate = new THREE.Mesh(
    new THREE.TorusGeometry(0.55, 0.12, 8, 20),
    makeMat(0x58cc02, 0x2a8f00),
  );
  gate.position.copy(td.path[0]);
  rootTd.add(gate);

  const base = new THREE.Mesh(
    new THREE.BoxGeometry(1.1, 1.1, 0.8),
    makeMat(0xffd166, 0xaa7700),
  );
  base.position.copy(td.path[td.path.length - 1]).add(new THREE.Vector3(0.2, 0, 0.2));
  rootTd.add(base);
  td.baseMesh = base;

  // Placement slots beside path
  const candidates = [
    [-3.2, 7.2], [-0.2, 7.2], [-3.0, 5.2], [0.2, 3.8],
    [3.0, 5.0], [3.0, 3.4], [-0.2, 2.4], [2.5, 1.2],
  ];
  for (const [x, y] of candidates) {
    const pad = new THREE.Mesh(
      new THREE.CylinderGeometry(0.42, 0.42, 0.12, 16),
      makeMat(0x2a4a36, 0x1a3324),
    );
    pad.rotation.x = Math.PI / 2;
    pad.position.set(x, y, 0);
    rootTd.add(pad);
    td.slots.push({ x, y, occupied: false, mesh: pad });
  }
}

function ownedPets() {
  return PET_DEFS.filter((p) => state.pets[p.id]?.owned);
}

function renderTdBar() {
  tdBar.innerHTML = '';
  const list = ownedPets();
  if (!list.length) {
    tdBar.innerHTML = '<div class="muted">先去弹珠台抽取萌宠</div>';
    return;
  }
  for (const p of list) {
    const lv = state.pets[p.id].level;
    const b = document.createElement('button');
    b.className = `slot-btn el-${p.element}${td.selectedPetId === p.id ? ' selected' : ''}`;
    b.type = 'button';
    b.innerHTML = `${p.emoji}<br>${p.name}<br>Lv${lv}`;
    b.onclick = () => {
      td.selectedPetId = p.id;
      renderTdBar();
      toast(`已选择 ${p.name}`);
    };
    tdBar.appendChild(b);
  }
}

function startWave() {
  if (td.lost || td.won) return;
  if (td.spawnLeft > 0 || td.enemies.length > 0) {
    toast('本波尚未结束');
    return;
  }
  if (td.wave >= td.maxWaves) {
    td.won = true;
    toast('全部波次胜利！');
    return;
  }
  td.wave += 1;
  td.running = true;
  td.spawnLeft = 4 + td.wave * 2;
  td.spawnCd = 0.2;
  toast(`第 ${td.wave}/${td.maxWaves} 波来袭`);
}

function spawnEnemy() {
  const el = pick(ELEMENTS);
  const mesh = new THREE.Mesh(
    new THREE.SphereGeometry(0.28, 12, 12),
    makeMat(EL_COLOR[el], EL_COLOR[el]),
  );
  mesh.position.copy(td.path[0]);
  rootTd.add(mesh);
  td.enemies.push({
    mesh,
    element: el,
    hp: 28 + td.wave * 10,
    maxHp: 28 + td.wave * 10,
    speed: 1.05 + td.wave * 0.08,
    slowT: 0,
    burnT: 0,
    burnDps: 0,
    dist: 0,
  });
}

function placeTowerAt(slot) {
  if (!td.selectedPetId || slot.occupied) return;
  const def = PET_DEFS.find((p) => p.id === td.selectedPetId);
  const prog = state.pets[td.selectedPetId];
  if (!def || !prog?.owned) return;

  const body = new THREE.Mesh(
    new THREE.CapsuleGeometry(0.28, 0.35, 4, 8),
    makeMat(EL_COLOR[def.element], EL_COLOR[def.element]),
  );
  body.position.set(slot.x, slot.y, 0.35);
  rootTd.add(body);

  const ring = new THREE.Mesh(
    new THREE.RingGeometry(1.1, 1.25, 24),
    new THREE.MeshBasicMaterial({ color: EL_COLOR[def.element], transparent: true, opacity: 0.35, side: THREE.DoubleSide }),
  );
  ring.position.set(slot.x, slot.y, 0.05);
  rootTd.add(ring);

  slot.occupied = true;
  td.towers.push({
    def,
    level: prog.level,
    mesh: body,
    ring,
    x: slot.x,
    y: slot.y,
    cd: 0,
    healCd: 0,
  });
  toast(`${def.emoji} 就位`);
}

function elementMul(atkEl, defEl) {
  if (BEATS[atkEl] === defEl) return 1.6;
  if (BEATS[defEl] === atkEl) return 0.65;
  return 1;
}

function updateTd(dt) {
  if (mode !== 'td') return;

  if (td.running && td.spawnLeft > 0) {
    td.spawnCd -= dt;
    if (td.spawnCd <= 0) {
      spawnEnemy();
      td.spawnLeft -= 1;
      td.spawnCd = 0.85;
    }
  }

  // Move enemies along polyline by arc length approximation
  const segs = [];
  let total = 0;
  for (let i = 0; i < td.path.length - 1; i++) {
    const len = td.path[i].distanceTo(td.path[i + 1]);
    segs.push({ a: td.path[i], b: td.path[i + 1], len, start: total });
    total += len;
  }

  for (const e of td.enemies) {
    if (e.slowT > 0) e.slowT -= dt;
    if (e.burnT > 0) {
      e.burnT -= dt;
      e.hp -= e.burnDps * dt;
    }
    const spd = e.speed * (e.slowT > 0 ? 0.55 : 1);
    e.dist += spd * dt;
    if (e.dist >= total) {
      td.baseHp -= 12;
      rootTd.remove(e.mesh);
      e.dead = true;
      if (td.baseHp <= 0) {
        td.baseHp = 0;
        td.lost = true;
        td.running = false;
        toast('基地失守 · 可点重启');
      }
      continue;
    }
    let seg = segs[segs.length - 1];
    for (const s of segs) {
      if (e.dist >= s.start && e.dist <= s.start + s.len) { seg = s; break; }
    }
    const t = clamp((e.dist - seg.start) / seg.len, 0, 1);
    e.mesh.position.lerpVectors(seg.a, seg.b, t);
  }
  td.enemies = td.enemies.filter((e) => !e.dead && e.hp > 0);
  for (const e of [...td.enemies]) {
    if (e.hp <= 0) {
      rootTd.remove(e.mesh);
      e.dead = true;
      state.candy += 1;
    }
  }
  td.enemies = td.enemies.filter((e) => !e.dead);

  // Towers fire
  for (const tw of td.towers) {
    tw.cd -= dt;
    tw.healCd -= dt;
    const range = 1.55;
    let target = null;
    let best = Infinity;
    for (const e of td.enemies) {
      const d = Math.hypot(e.mesh.position.x - tw.x, e.mesh.position.y - tw.y);
      if (d <= range && d < best) { best = d; target = e; }
    }

    if (tw.def.skill === 'heal' && tw.healCd <= 0) {
      // visual pulse — restore tiny candy as "team heal" economy juice
      tw.healCd = 3.2;
      state.candy += 1;
    }

    if (target && tw.cd <= 0) {
      tw.cd = 0.75;
      const dmg = petAtk(tw.level) * elementMul(tw.def.element, target.element);
      const bolt = new THREE.Mesh(
        new THREE.SphereGeometry(0.1, 8, 8),
        makeMat(EL_COLOR[tw.def.element], EL_COLOR[tw.def.element]),
      );
      bolt.position.set(tw.x, tw.y, 0.5);
      rootTd.add(bolt);
      td.projectiles.push({
        mesh: bolt,
        target,
        speed: 7,
        dmg,
        skill: tw.def.skill,
        element: tw.def.element,
      });
    }
  }

  for (const p of td.projectiles) {
    if (!p.target || p.target.dead || p.target.hp <= 0) {
      rootTd.remove(p.mesh);
      p.dead = true;
      continue;
    }
    const tp = p.target.mesh.position;
    const dir = new THREE.Vector3().subVectors(tp, p.mesh.position);
    const dist = dir.length();
    if (dist < 0.25) {
      p.target.hp -= p.dmg;
      if (p.skill === 'slow') p.target.slowT = 1.6;
      if (p.skill === 'burn') {
        p.target.burnT = 2.2;
        p.target.burnDps = 6 + p.dmg * 0.08;
      }
      rootTd.remove(p.mesh);
      p.dead = true;
    } else {
      dir.multiplyScalar((p.speed * dt) / dist);
      p.mesh.position.add(dir);
    }
  }
  td.projectiles = td.projectiles.filter((p) => !p.dead);

  if (td.running && td.spawnLeft <= 0 && td.enemies.length === 0) {
    td.running = false;
    state.candy += 5 + td.wave * 2;
    if (td.wave >= td.maxWaves) {
      td.won = true;
      toast('通关胜利！糖果已结算');
    } else {
      toast(`波次清除 · 准备下一波`);
    }
    refreshHud();
  }

  if (td.baseMesh) {
    const s = 0.85 + 0.15 * (td.baseHp / td.baseMax);
    td.baseMesh.scale.setScalar(s);
  }
}

function renderCodex() {
  codexList.innerHTML = '';
  for (const p of PET_DEFS) {
    const prog = state.pets[p.id];
    const owned = !!prog?.owned;
    const lv = prog?.level || 1;
    const card = document.createElement('div');
    card.className = 'pet-card';
    card.innerHTML = `
      <div class="avatar el-${p.element}">${p.emoji}</div>
      <div>
        <div style="font-weight:900">${p.name}
          <span class="tag el-${p.element}">${EL_CN[p.element]}</span>
        </div>
        <div class="muted">${owned ? `Lv${lv} · ATK ${petAtk(lv)} · HP ${petHp(lv)} · ${p.blurb}` : '未拥有 · 弹珠台抽取'}</div>
      </div>
      <div></div>
    `;
    const actions = card.lastElementChild;
    if (owned) {
      const cost = upgradeCost(lv);
      const up = document.createElement('button');
      up.className = 'btn primary';
      up.type = 'button';
      up.textContent = `升级 ${cost}🍬`;
      up.disabled = state.candy < cost;
      up.onclick = () => {
        if (state.candy < cost) return;
        state.candy -= cost;
        state.pets[p.id].level += 1;
        toast(`${p.name} → Lv${state.pets[p.id].level}`);
        refreshHud();
        renderCodex();
        if (mode === 'td') renderTdBar();
      };
      actions.appendChild(up);
    }
    codexList.appendChild(card);
  }
}

/* ---------------- Mode / Input ---------------- */
function setMode(next) {
  mode = next;
  panelCodex.classList.toggle('show', mode === 'codex');
  tdBar.classList.toggle('show', mode === 'td');
  rootPachinko.visible = mode === 'pachinko';
  rootTd.visible = mode === 'td';
  if (mode === 'td') {
    renderTdBar();
    if (!td.slots.length) buildTd();
  }
  if (mode === 'codex') renderCodex();
  refreshHud();
}

function resize() {
  const w = wrap.clientWidth;
  const h = wrap.clientHeight;
  renderer.setSize(w, h, false);
  camera.aspect = w / h;
  camera.updateProjectionMatrix();
}

function ndcFromEvent(ev) {
  const rect = canvas.getBoundingClientRect();
  const x = ((ev.clientX - rect.left) / rect.width) * 2 - 1;
  const y = -(((ev.clientY - rect.top) / rect.height) * 2 - 1);
  return { x, y };
}

function hitTdSlot(ev) {
  const { x, y } = ndcFromEvent(ev);
  const v = new THREE.Vector3(x, y, 0.5).unproject(camera);
  const dir = v.sub(camera.position).normalize();
  const t = -camera.position.z / dir.z;
  const p = camera.position.clone().add(dir.multiplyScalar(t));
  let best = null;
  let bestD = 0.7;
  for (const s of td.slots) {
    const d = Math.hypot(s.x - p.x, s.y - p.y);
    if (d < bestD) { bestD = d; best = s; }
  }
  return best;
}

canvas.addEventListener('pointerdown', (ev) => {
  if (mode === 'pachinko') {
    spawnMarble();
    return;
  }
  if (mode === 'td') {
    const slot = hitTdSlot(ev);
    if (slot) placeTowerAt(slot);
  }
});

btnPachinko.onclick = () => setMode('pachinko');
btnTd.onclick = () => setMode('td');
btnCodex.onclick = () => setMode('codex');
btnShoot.onclick = () => {
  if (mode === 'pachinko') spawnMarble();
  else if (mode === 'td') startWave();
};
btnRestart.onclick = () => {
  state = defaultState();
  pachinko.marble = null;
  buildPachinko();
  buildTd();
  setMode('pachinko');
  toast('进度已重置');
  refreshHud();
  renderCodex();
};

window.addEventListener('resize', resize);

/* ---------------- Loop ---------------- */
buildPachinko();
buildTd();
setMode('pachinko');
resize();
refreshHud();
renderCodex();

let last = performance.now();
function frame(now) {
  const dt = clamp((now - last) / 1000, 0, 0.05);
  last = now;

  // Marble regen
  if (state.marbles < state.marblesMax) {
    state.marbleRegen += dt;
    if (state.marbleRegen >= 4.5) {
      state.marbleRegen = 0;
      state.marbles += 1;
      refreshHud();
    }
  }

  if (toastT > 0) {
    toastT -= dt;
    if (toastT <= 0) elToast.classList.remove('show');
  }

  if (mode === 'pachinko') updatePachinko(dt);
  if (mode === 'td') updateTd(dt);

  // Gentle idle motion
  rootPachinko.rotation.y = Math.sin(now * 0.0004) * 0.03;
  rootTd.rotation.y = Math.sin(now * 0.00035) * 0.025;

  renderer.render(scene, camera);
  requestAnimationFrame(frame);
}
requestAnimationFrame(frame);
