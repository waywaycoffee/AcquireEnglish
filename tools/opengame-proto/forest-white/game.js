import * as THREE from 'three';
import {
  ForestGameApi,
  mergeStatsIntoGameState,
  unlockEligibility,
  rarePetEligibility,
  unlockRuleText,
  TASK_MARBLE_REWARD,
  DAILY_MARBLE_CAP,
  UNLOCK_CANDY_REWARD,
} from './api.js';

/** 定稿 · 萌宠森林守卫 — 可玩原型（程序生成 Q 卡通风，非美术定稿级场景） */

const ELEMENTS = ['fire', 'water', 'grass', 'rock', 'elec'];
const EL_CN = { fire: '火', water: '水', grass: '草', rock: '岩', elec: '电' };
const EL_COLOR = {
  fire: 0xff8a65, water: 0x81d4fa, grass: 0xa5d6a7, rock: 0xffcc80, elec: 0xfff59d,
};
/** 火克草、草克水、水克火；岩抗火；电克草 */
const BEATS = { fire: 'grass', grass: 'water', water: 'fire', elec: 'grass' };

const PET_DEFS = [
  { id: 'sparkFrog', name: '焰蛙', emoji: '🐸', element: 'fire', skill: 'burn', blurb: '灼烧', rare: false },
  { id: 'dewMush', name: '露菇', emoji: '🍄', element: 'water', skill: 'slow', blurb: '减速', rare: false },
  { id: 'leafCat', name: '叶猫', emoji: '🐱', element: 'grass', skill: 'heal', blurb: '自愈', rare: false },
  { id: 'pebbleBug', name: '石虫', emoji: '🐛', element: 'rock', skill: 'slow', blurb: '岩甲', rare: false },
  { id: 'voltPup', name: '电犬', emoji: '🐶', element: 'elec', skill: 'burn', blurb: '感电', rare: false },
  { id: 'prismOwl', name: '棱镜鸮', emoji: '🦉', element: 'elec', skill: 'burn', blurb: '稀有炮台', rare: true },
  { id: 'magmaCub', name: '熔岩团', emoji: '🔥', element: 'fire', skill: 'burn', blurb: '稀有灼烧', rare: true },
];

const STAGES = [
  { id: 1, name: '露珠谷', waves: 5, hpMul: 1, reward: 8 },
  { id: 2, name: '蘑菇径', waves: 6, hpMul: 1.15, reward: 12 },
  { id: 3, name: '琥珀林', waves: 7, hpMul: 1.3, reward: 16 },
  { id: 4, name: '雷鸣崖', waves: 8, hpMul: 1.45, reward: 22 },
  { id: 5, name: '糖晶堡', waves: 9, hpMul: 1.6, reward: 28 },
];

const SAVE_KEY = 'forest_white_proto_v3';
const SHARD_CRAFT = 12;

const api = new ForestGameApi();

function clamp(v, a, b) { return Math.max(a, Math.min(b, v)); }
function rand(a, b) { return a + Math.random() * (b - a); }
function pick(arr) { return arr[(Math.random() * arr.length) | 0]; }
function uid(prefix = 'p') { return `${prefix}_${Math.random().toString(36).slice(2, 9)}`; }

function defaultState() {
  const starter = uid();
  return {
    candy: 20,
    marbles: 3,
    marblesMax: 24,
    petShards: 0,
    wordbookId: 'cet4_core',
    wordbookTitle: '四级核心词',
    stageId: 1,
    maxWaveByStage: {},
    instances: [
      { id: starter, defId: 'sparkFrog', level: 1, wordbookId: 'cet4_core', listed: false },
    ],
    unlockClaimed: 0,
    collectionClaimed: {},
    displayName: '我',
  };
}

function migrateState(raw) {
  const base = defaultState();
  if (!raw) return base;
  if (raw.instances) return { ...base, ...raw };
  const instances = [];
  for (const [defId, prog] of Object.entries(raw.pets || {})) {
    if (prog?.owned) instances.push({ id: uid(), defId, level: prog.level || 1, wordbookId: base.wordbookId, listed: false });
  }
  if (!instances.length) instances.push(...base.instances);
  const { pets, marbleRegen, ...rest } = raw;
  return { ...base, ...rest, instances };
}

function loadState() {
  try {
    const raw = JSON.parse(localStorage.getItem(SAVE_KEY) || 'null');
    return migrateState(raw);
  } catch {
    return defaultState();
  }
}

let state = loadState();

function saveState() {
  localStorage.setItem(SAVE_KEY, JSON.stringify(state));
  api.saveInventory({
    marbles: state.marbles,
    candy: state.candy,
    petShards: state.petShards,
    instances: state.instances,
    stageId: state.stageId,
    maxWaveByStage: state.maxWaveByStage,
  }).catch(() => {});
}

function petAtk(level, inst) {
  const bonus = inst?.atkBonus || 0;
  return 10 + level * 5 + bonus;
}
function petAspd(level, inst) {
  const bonus = inst?.aspBonus || 0;
  return clamp(1.35 - level * 0.04 - bonus * 0.02, 0.38, 1.35);
}
function petHp(level, inst) {
  const bonus = inst?.hpBonus || 0;
  return 36 + level * 14 + bonus;
}
function upgradeCost(level) { return 8 + level * 6; }

function defForInst(inst) {
  return PET_DEFS.find((d) => d.id === inst.defId) || PET_DEFS[0];
}

function elementMul(atkEl, defEl) {
  if (atkEl === 'fire' && defEl === 'rock') return 0.55;
  if (BEATS[atkEl] === defEl) return 1.65;
  if (BEATS[defEl] === atkEl) return 0.7;
  return 1;
}

/* --- Toon look --- */
let gradientMap;
function ensureGradientMap() {
  if (gradientMap) return gradientMap;
  const tex = new THREE.DataTexture(new Uint8Array([0, 128, 255]), 3, 1, THREE.RedFormat);
  tex.needsUpdate = true;
  tex.minFilter = THREE.NearestFilter;
  tex.magFilter = THREE.NearestFilter;
  gradientMap = tex;
  return gradientMap;
}

function toonMat(color, emissive = 0x000000) {
  return new THREE.MeshToonMaterial({
    color,
    emissive,
    emissiveIntensity: 0.08,
    gradientMap: ensureGradientMap(),
  });
}

function addCuteFace(group, tint = 0x222222) {
  const eyeGeo = new THREE.SphereGeometry(0.06, 8, 8);
  const eyeMat = toonMat(tint);
  const le = new THREE.Mesh(eyeGeo, eyeMat);
  const re = le.clone();
  le.position.set(-0.1, 0.08, 0.22);
  re.position.set(0.1, 0.08, 0.22);
  const cheek = new THREE.Mesh(new THREE.SphereGeometry(0.05, 8, 8), toonMat(0xff8a80));
  cheek.position.set(0, -0.02, 0.2);
  group.add(le, re, cheek);
}

function slimeMesh(color) {
  const g = new THREE.Group();
  const body = new THREE.Mesh(new THREE.SphereGeometry(0.32, 14, 12), toonMat(color, color));
  body.scale.set(1.1, 0.85, 1);
  g.add(body);
  const shine = new THREE.Mesh(new THREE.SphereGeometry(0.08, 8, 8), toonMat(0xffffff));
  shine.position.set(-0.08, 0.12, 0.24);
  g.add(shine);
  return g;
}

function petMesh(def) {
  const g = new THREE.Group();
  const col = EL_COLOR[def.element];
  const body = new THREE.Mesh(new THREE.CapsuleGeometry(0.26, 0.3, 5, 10), toonMat(col, col));
  body.position.y = 0.05;
  g.add(body);
  addCuteFace(g);
  return g;
}

const wrap = document.getElementById('stage-wrap');
const canvas = document.getElementById('c');
const elCandy = document.getElementById('candy');
const elMarbles = document.getElementById('marbles');
const elShards = document.getElementById('shards');
const elMode = document.getElementById('modePill');
const elApiMode = document.getElementById('apiMode');
const elHint = document.getElementById('hint');
const elToast = document.getElementById('toast');
const panels = {
  codex: document.getElementById('panelCodex'),
  trade: document.getElementById('panelTrade'),
  stages: document.getElementById('panelStages'),
  leaderboard: document.getElementById('panelLeaderboard'),
  learn: document.getElementById('panelLearn'),
};
const codexList = document.getElementById('codexList');
const tradeList = document.getElementById('tradeList');
const tradeSellList = document.getElementById('tradeSellList');
const stageGrid = document.getElementById('stageGrid');
const leaderboardList = document.getElementById('leaderboardList');
const learnStats = document.getElementById('learnStats');
const practiceLink = document.getElementById('practiceLink');
const tdBar = document.getElementById('td-bar');
const unlockModal = document.getElementById('unlockModal');
const unlockModalText = document.getElementById('unlockModalText');

const btnPachinko = document.getElementById('btnPachinko');
const btnTd = document.getElementById('btnTd');
const btnCodex = document.getElementById('btnCodex');
const btnTrade = document.getElementById('btnTrade');
const btnStages = document.getElementById('btnStages');
const btnLeaderboard = document.getElementById('btnLeaderboard');
const btnLearn = document.getElementById('btnLearn');
const btnShoot = document.getElementById('btnShoot');
const btnRestart = document.getElementById('btnRestart');
const btnSimPractice = document.getElementById('btnSimPractice');
const btnBoostUnlock = document.getElementById('btnBoostUnlock');
const btnUnlockPet = document.getElementById('btnUnlockPet');
const btnUnlockCandy = document.getElementById('btnUnlockCandy');
const btnUnlockDismiss = document.getElementById('btnUnlockDismiss');

let mode = 'pachinko';
let toastT = 0;
let selectedPracticeTask = 'fsrs_review';

const renderer = new THREE.WebGLRenderer({ canvas, antialias: true, alpha: true });
renderer.setPixelRatio(Math.min(devicePixelRatio, 2));
renderer.outputColorSpace = THREE.SRGBColorSpace;
const scene = new THREE.Scene();
scene.background = new THREE.Color(0xa8dcc0);
const camera = new THREE.PerspectiveCamera(42, 9 / 16, 0.1, 100);
camera.position.set(0, 10.2, 16);
camera.lookAt(0, 3.2, 0);

const hemi = new THREE.HemisphereLight(0xfff3e6, 0x7eb893, 1.25);
scene.add(hemi);
const sun = new THREE.DirectionalLight(0xffffff, 0.75);
sun.position.set(3, 14, 8);
scene.add(sun);
const rim = new THREE.DirectionalLight(0xffe0f7, 0.35);
rim.position.set(-6, 4, -4);
scene.add(rim);

const rootPachinko = new THREE.Group();
const rootTd = new THREE.Group();
scene.add(rootPachinko, rootTd);
rootTd.visible = false;

function toast(msg) {
  elToast.textContent = msg;
  elToast.classList.add('show');
  toastT = 1.6;
}

function ownedInstances() {
  return state.instances.filter((i) => !i.listed);
}

function refreshHud() {
  elCandy.textContent = String(state.candy | 0);
  elMarbles.textContent = String(state.marbles | 0);
  elShards.textContent = String(state.petShards | 0);
  elApiMode.textContent = api.modeLabel();
  elMode.textContent = { pachinko: '弹珠台', td: '塔防', codex: '图鉴', trade: '交易', stages: '关卡', leaderboard: '榜', learn: '学习' }[mode] || mode;
  const stage = STAGES.find((s) => s.id === state.stageId) || STAGES[0];
  btnShoot.disabled = mode === 'pachinko'
    ? state.marbles <= 0 || !!pachinko.marble
    : mode !== 'td';
  btnShoot.textContent = mode === 'pachinko' ? '发射' : mode === 'td' ? '下一波' : '—';
  elHint.textContent = mode === 'pachinko'
    ? '学习获得弹珠 · 抽奖只得糖果/碎片（不自动恢复）'
    : mode === 'td'
      ? `${stage.name} · 选萌宠点空地 · 克制：火→草→水→火，电→草，岩抗火`
      : mode === 'learn'
        ? `每日弹珠上限 mock ${DAILY_MARBLE_CAP} · ${unlockRuleText()}`
        : '糖果=爱快学习积分 · 升级与交易均耗糖果';
  saveState();
}

/* ---------- Pachinko ---------- */
const pachinko = { pegs: [], slots: [], marble: null };

function buildPachinko() {
  while (rootPachinko.children.length) rootPachinko.remove(rootPachinko.children[0]);
  pachinko.pegs = [];
  pachinko.slots = [];

  const back = new THREE.Mesh(new THREE.PlaneGeometry(8.2, 13), toonMat(0xb8e8c8));
  back.position.set(0, 4.2, -0.45);
  rootPachinko.add(back);

  const frame = new THREE.Mesh(new THREE.BoxGeometry(8.4, 13.2, 0.3), toonMat(0xffccbc));
  frame.position.set(0, 4.2, -0.58);
  rootPachinko.add(frame);

  for (let row = 0; row < 7; row++) {
    const cols = row % 2 === 0 ? 6 : 5;
    for (let col = 0; col < cols; col++) {
      const x = -2.8 + col * 1.15 + (row % 2 ? 0.55 : 0);
      const y = 9.2 - row * 1.05;
      const peg = new THREE.Mesh(new THREE.SphereGeometry(0.17, 10, 10), toonMat(0xfff9c4, 0xffecb3));
      peg.position.set(x, y, 0);
      rootPachinko.add(peg);
      pachinko.pegs.push({ x, y, r: 0.2 });
    }
  }

  const wallGeo = new THREE.BoxGeometry(0.16, 10.6, 0.35);
  const left = new THREE.Mesh(wallGeo, toonMat(0xf8bbd0));
  left.position.set(-3.5, 5.4, 0);
  const right = left.clone();
  right.position.x = 3.5;
  rootPachinko.add(left, right);

  const rewards = [
    { label: '🍬×2', kind: 'candy', amount: 2, color: 0xffe082 },
    { label: '🍬×5', kind: 'candy', amount: 5, color: 0xffcc80 },
    { label: '✨×2', kind: 'shard', amount: 2, color: 0xce93d8 },
    { label: '🍬×3', kind: 'candy', amount: 3, color: 0xfff59d },
    { label: '✨×3', kind: 'shard', amount: 3, color: 0x80cbc4 },
  ];
  const slotW = 6.6 / rewards.length;
  rewards.forEach((r, i) => {
    const x = -3.3 + slotW * (i + 0.5);
    const mesh = new THREE.Mesh(new THREE.BoxGeometry(slotW * 0.9, 0.65, 0.3), toonMat(r.color, r.color));
    mesh.position.set(x, 0.55, 0);
    rootPachinko.add(mesh);
    pachinko.slots.push({ x, w: slotW * 0.9, ...r });
  });

  const funnel = new THREE.Mesh(new THREE.CylinderGeometry(0.4, 0.5, 0.3, 14), toonMat(0x81c784));
  funnel.position.set(0, 10.65, 0.1);
  rootPachinko.add(funnel);
}

function spawnMarble() {
  if (state.marbles <= 0 || pachinko.marble) {
    if (state.marbles <= 0) toast('弹珠不足 · 去学习领取');
    return;
  }
  state.marbles -= 1;
  const ball = new THREE.Mesh(new THREE.SphereGeometry(0.22, 16, 16), toonMat(0xffffff, 0xe3f2fd));
  const x = rand(-0.7, 0.7);
  ball.position.set(x, 10.35, 0);
  rootPachinko.add(ball);
  pachinko.marble = { mesh: ball, x, y: 10.35, vx: rand(-0.5, 0.5), vy: -0.15, r: 0.22 };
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
  m.x += nx * (min - dist);
  m.y += ny * (min - dist);
  const vn = m.vx * nx + m.vy * ny;
  if (vn < 0) {
    m.vx -= 1.6 * vn * nx;
    m.vy -= 1.6 * vn * ny;
  }
  m.vx += rand(-0.35, 0.35);
}

function grantSlotReward(slot) {
  if (slot.kind === 'candy') {
    state.candy += slot.amount;
    toast(`糖果 +${slot.amount}`);
  } else {
    state.petShards += slot.amount;
    toast(`碎片 +${slot.amount}`);
    if (state.petShards >= SHARD_CRAFT) {
      state.petShards -= SHARD_CRAFT;
      const def = pick(PET_DEFS.filter((d) => !d.rare));
      const inst = { id: uid(), defId: def.id, level: 1, wordbookId: state.wordbookId, listed: false };
      state.instances.push(inst);
      toast(`碎片合成 ${def.emoji}${def.name}`);
      checkCollectionAward();
    }
  }
  refreshHud();
  renderCodex();
}

function updatePachinko(dt) {
  const m = pachinko.marble;
  if (!m) return;
  m.vy -= 13 * dt;
  m.vx *= 0.998;
  m.x += m.vx * dt;
  m.y += m.vy * dt;
  if (m.x - m.r < -3.5) { m.x = -3.5 + m.r; m.vx = Math.abs(m.vx) * 0.72; }
  if (m.x + m.r > 3.5) { m.x = 3.5 - m.r; m.vx = -Math.abs(m.vx) * 0.72; }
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
    grantSlotReward(hit);
  }
}

/* ---------- TD ---------- */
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
  selectedInstId: null,
  running: false,
  won: false,
  lost: false,
  slots: [],
  baseMesh: null,
  reportedWave: 0,
};

function currentStage() {
  return STAGES.find((s) => s.id === state.stageId) || STAGES[0];
}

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
  const st = currentStage();
  td.maxWaves = st.waves;
  td.baseHp = 100;
  td.baseMax = 100;
  td.wave = 0;
  td.spawnLeft = 0;
  td.running = false;
  td.won = false;
  td.lost = false;
  td.reportedWave = state.maxWaveByStage[state.stageId] || 0;
  td.slots = [];

  const ground = new THREE.Mesh(new THREE.PlaneGeometry(10, 12), toonMat(0x9ad7b4));
  ground.position.set(0, 5, -0.55);
  rootTd.add(ground);

  for (let i = 0; i < td.path.length - 1; i++) {
    const a = td.path[i];
    const b = td.path[i + 1];
    const mid = a.clone().add(b).multiplyScalar(0.5);
    const len = a.distanceTo(b);
    const road = new THREE.Mesh(
      new THREE.BoxGeometry(Math.abs(a.x - b.x) < 0.01 ? 0.75 : len, Math.abs(a.y - b.y) < 0.01 ? 0.75 : len, 0.1),
      toonMat(0xffd8a8),
    );
    road.position.copy(mid);
    rootTd.add(road);
  }

  const gate = slimeMesh(0x81c784);
  gate.position.copy(td.path[0]);
  rootTd.add(gate);

  const baseG = new THREE.Group();
  const base = new THREE.Mesh(new THREE.BoxGeometry(1, 1, 0.7), toonMat(0xffe082, 0xffca28));
  baseG.add(base);
  addCuteFace(baseG);
  baseG.position.copy(td.path[td.path.length - 1]).add(new THREE.Vector3(0.15, 0, 0.15));
  rootTd.add(baseG);
  td.baseMesh = baseG;

  const candidates = [
    [-3.2, 7.2], [-0.2, 7.2], [-3.0, 5.2], [0.2, 3.8],
    [3.0, 5.0], [3.0, 3.4], [-0.2, 2.4], [2.5, 1.2],
  ];
  for (const [x, y] of candidates) {
    const pad = new THREE.Mesh(new THREE.CylinderGeometry(0.4, 0.4, 0.1, 14), toonMat(0xe1bee7));
    pad.rotation.x = Math.PI / 2;
    pad.position.set(x, y, 0);
    rootTd.add(pad);
    td.slots.push({ x, y, occupied: false, mesh: pad });
  }
}

function renderTdBar() {
  tdBar.innerHTML = '';
  const list = ownedInstances();
  if (!list.length) {
    tdBar.innerHTML = '<span class="muted">无萌宠 · 去学习或碎片合成</span>';
    return;
  }
  for (const inst of list) {
    const def = defForInst(inst);
    const b = document.createElement('button');
    b.className = `slot-btn el-${def.element}${td.selectedInstId === inst.id ? ' selected' : ''}`;
    b.type = 'button';
    b.innerHTML = `${def.emoji}<br>${def.name}<br>Lv${inst.level}`;
    b.onclick = () => { td.selectedInstId = inst.id; renderTdBar(); toast(`出战 ${def.name}`); };
    tdBar.appendChild(b);
  }
}

function startWave() {
  if (td.lost || td.won) return;
  if (td.spawnLeft > 0 || td.enemies.length > 0) { toast('本波进行中'); return; }
  if (td.wave >= td.maxWaves) { td.won = true; finishStage(); return; }
  td.wave += 1;
  td.running = true;
  td.spawnLeft = 3 + td.wave * 2;
  td.spawnCd = 0.2;
  toast(`第 ${td.wave}/${td.maxWaves} 波`);
}

function spawnEnemy() {
  const el = pick(ELEMENTS);
  const slime = slimeMesh(EL_COLOR[el]);
  slime.position.copy(td.path[0]);
  rootTd.add(slime);
  const st = currentStage();
  const hp = (24 + td.wave * 9) * st.hpMul;
  td.enemies.push({
    mesh: slime,
    element: el,
    hp,
    maxHp: hp,
    speed: 1 + td.wave * 0.07,
    slowT: 0,
    burnT: 0,
    burnDps: 0,
    dist: 0,
  });
}

async function finishStage() {
  const st = currentStage();
  state.candy += st.reward;
  const best = Math.max(state.maxWaveByStage[state.stageId] || 0, td.wave);
  state.maxWaveByStage[state.stageId] = best;
  td.reportedWave = best;
  toast(`通关 +${st.reward} 糖果`);
  await api.postLeaderboardScore({
    displayName: state.displayName,
    maxWave: best,
    stageId: state.stageId,
    stageProgress: state.stageId,
  });
  refreshHud();
}

function placeTowerAt(slot) {
  if (!td.selectedInstId || slot.occupied) return;
  const inst = state.instances.find((i) => i.id === td.selectedInstId);
  if (!inst || inst.listed) return;
  const def = defForInst(inst);
  const g = petMesh(def);
  g.position.set(slot.x, slot.y, 0.35);
  rootTd.add(g);
  slot.occupied = true;
  const cdBase = petAspd(inst.level, inst);
  td.towers.push({
    inst,
    def,
    mesh: g,
    x: slot.x,
    y: slot.y,
    cd: 0,
    cdNeed: cdBase,
    healCd: 0,
  });
  api.reportDeployedPet({
    instanceId: inst.id,
    defId: def.id,
    wordbookId: inst.wordbookId || state.wordbookId,
    stageId: state.stageId,
    wave: td.wave,
  });
  toast(`${def.emoji} 上报词书 ${inst.wordbookId || state.wordbookId}`);
}

function updateTd(dt) {
  if (mode !== 'td') return;
  const st = currentStage();

  if (td.running && td.spawnLeft > 0) {
    td.spawnCd -= dt;
    if (td.spawnCd <= 0) {
      spawnEnemy();
      td.spawnLeft -= 1;
      td.spawnCd = 0.8;
    }
  }

  const segs = [];
  let total = 0;
  for (let i = 0; i < td.path.length - 1; i++) {
    const len = td.path[i].distanceTo(td.path[i + 1]);
    segs.push({ a: td.path[i], b: td.path[i + 1], len, start: total });
    total += len;
  }

  for (const e of td.enemies) {
    if (e.slowT > 0) e.slowT -= dt;
    if (e.burnT > 0) { e.burnT -= dt; e.hp -= e.burnDps * dt; }
    const spd = e.speed * (e.slowT > 0 ? 0.55 : 1);
    e.dist += spd * dt;
    if (e.dist >= total) {
      td.baseHp -= 10;
      rootTd.remove(e.mesh);
      e.dead = true;
      if (td.baseHp <= 0) {
        td.baseHp = 0;
        td.lost = true;
        td.running = false;
        const best = Math.max(state.maxWaveByStage[state.stageId] || 0, td.wave);
        state.maxWaveByStage[state.stageId] = best;
        api.postLeaderboardScore({
          displayName: state.displayName,
          maxWave: best,
          stageId: state.stageId,
          stageProgress: state.stageId,
        });
        toast('基地失守 · 已记录最高波次');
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

  for (const tw of td.towers) {
    tw.cd -= dt;
    const range = 1.6;
    let target = null;
    let best = Infinity;
    for (const e of td.enemies) {
      const d = Math.hypot(e.mesh.position.x - tw.x, e.mesh.position.y - tw.y);
      if (d <= range && d < best) { best = d; target = e; }
    }
    if (tw.def.skill === 'heal' && tw.healCd <= 0) {
      tw.healCd = 3;
      state.candy += 1;
    }
    if (target && tw.cd <= 0) {
      tw.cd = tw.cdNeed;
      const dmg = petAtk(tw.inst.level, tw.inst) * elementMul(tw.def.element, target.element);
      const bolt = new THREE.Mesh(new THREE.SphereGeometry(0.09, 8, 8), toonMat(EL_COLOR[tw.def.element]));
      bolt.position.set(tw.x, tw.y, 0.4);
      rootTd.add(bolt);
      td.projectiles.push({ mesh: bolt, target, speed: 7.5, dmg, skill: tw.def.skill, element: tw.def.element });
    }
  }

  for (const p of td.projectiles) {
    if (!p.target || p.target.dead) {
      rootTd.remove(p.mesh);
      p.dead = true;
      continue;
    }
    const tp = p.target.mesh.position;
    const dir = new THREE.Vector3().subVectors(tp, p.mesh.position);
    const dist = dir.length();
    if (dist < 0.22) {
      p.target.hp -= p.dmg;
      if (p.skill === 'slow') p.target.slowT = 1.5;
      if (p.skill === 'burn') { p.target.burnT = 2; p.target.burnDps = 5 + p.dmg * 0.07; }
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
    state.candy += 3 + td.wave;
    const best = Math.max(state.maxWaveByStage[state.stageId] || 0, td.wave);
    state.maxWaveByStage[state.stageId] = best;
    if (td.wave >= td.maxWaves) {
      td.won = true;
      finishStage();
    } else {
      toast(`波次清除 · 最高 ${best}`);
      api.postLeaderboardScore({
        displayName: state.displayName,
        maxWave: best,
        stageId: state.stageId,
        stageProgress: state.stageId,
      });
    }
    refreshHud();
  }

  if (td.baseMesh) {
    const s = 0.82 + 0.18 * (td.baseHp / td.baseMax);
    td.baseMesh.scale.setScalar(s);
  }
}

/* ---------- UI panels ---------- */
function statUp(inst, field) {
  const cost = upgradeCost(inst.level);
  if (state.candy < cost) return;
  state.candy -= cost;
  inst.level += 1;
  inst[field] = (inst[field] || 0) + 1;
  toast('升级成功');
  refreshHud();
  renderCodex();
  if (mode === 'td') renderTdBar();
}

function renderCodex() {
  codexList.innerHTML = '';
  for (const inst of ownedInstances()) {
    const def = defForInst(inst);
    const card = document.createElement('div');
    card.className = 'pet-card';
    card.innerHTML = `
      <div class="avatar el-${def.element}">${def.emoji}</div>
      <div>
        <div style="font-weight:900">${def.name}${def.rare ? '·稀有' : ''}
          <span class="tag el-${def.element}">${EL_CN[def.element]}</span>
        </div>
        <div class="muted">Lv${inst.level} · 书:${inst.wordbookId || state.wordbookId}</div>
        <div class="muted">ATK ${petAtk(inst.level, inst)} · 攻速 ${petAspd(inst.level, inst).toFixed(2)}s · HP ${petHp(inst.level, inst)}</div>
      </div>
      <div style="display:flex;flex-direction:column;gap:4px"></div>`;
    const actions = card.lastElementChild;
    const cost = upgradeCost(inst.level);
    const mk = (label, field) => {
      const b = document.createElement('button');
      b.className = 'btn primary';
      b.type = 'button';
      b.textContent = `${label} ${cost}🍬`;
      b.disabled = state.candy < cost;
      b.onclick = () => statUp(inst, field);
      return b;
    };
    actions.append(mk('ATK', 'atkBonus'), mk('HP', 'hpBonus'), mk('攻速', 'aspBonus'));
    codexList.appendChild(card);
  }
}

async function renderTrade() {
  tradeList.innerHTML = '';
  tradeSellList.innerHTML = '';
  try {
    const sellRes = await api.getTradeSellList();
    const buyRes = await api.getTradeBuyList();
    const h = document.createElement('p');
    h.className = 'muted';
    h.textContent = '出售挂单';
    tradeList.appendChild(h);
    for (const row of sellRes.listings || []) {
      const def = PET_DEFS.find((d) => d.id === row.defId) || PET_DEFS[0];
      const div = document.createElement('div');
      div.className = 'list-row';
      div.innerHTML = `<span>${def.emoji} ${def.name} Lv${row.level} · ${row.priceCandy}🍬</span>`;
      const b = document.createElement('button');
      b.className = 'btn primary';
      b.type = 'button';
      b.textContent = '购买';
      b.onclick = async () => {
        if (state.candy < row.priceCandy) { toast('糖果不足'); return; }
        const res = await api.buySellListing({ listingId: row.listingId, buyerCandy: state.candy });
        state.candy -= row.priceCandy;
        state.instances.push({
          id: uid(),
          defId: row.defId,
          level: row.level,
          wordbookId: row.wordbookId || state.wordbookId,
          listed: false,
        });
        toast(`购入 ${def.name}`);
        refreshHud();
        renderTrade();
        renderCodex();
      };
      div.appendChild(b);
      tradeList.appendChild(div);
    }
    const h2 = document.createElement('p');
    h2.className = 'muted';
    h2.style.marginTop = '10px';
    h2.textContent = '求购挂单（mock）';
    tradeList.appendChild(h2);
    for (const w of buyRes.wanted || []) {
      const div = document.createElement('div');
      div.className = 'list-row';
      div.innerHTML = `<span>${w.buyerName} 求 ${EL_CN[w.element] || w.element} ≤${w.maxPriceCandy}🍬</span>`;
      tradeList.appendChild(div);
    }
  } catch (e) {
    tradeList.innerHTML = `<p class="muted">交易加载失败: ${e.message}</p>`;
  }

  for (const inst of ownedInstances()) {
    const def = defForInst(inst);
    const card = document.createElement('div');
    card.className = 'pet-card';
    card.innerHTML = `<div class="avatar el-${def.element}">${def.emoji}</div>
      <div><div style="font-weight:900">${def.name}</div><div class="muted">Lv${inst.level}</div></div>
      <div style="display:flex;gap:4px;align-items:center">
        <input type="number" min="5" max="999" value="20" class="price-in" />
        <button class="btn" type="button">挂单</button>
      </div>`;
    const [input, btn] = [card.querySelector('.price-in'), card.querySelector('button')];
    btn.onclick = async () => {
      const price = Number(input.value) || 20;
      inst.listed = true;
      await api.sellPetListing({
        instanceId: inst.id,
        defId: def.id,
        element: def.element,
        level: inst.level,
        priceCandy: price,
        wordbookId: inst.wordbookId,
      });
      state.instances = state.instances.filter((i) => i.id !== inst.id);
      toast('已挂单');
      renderTrade();
      renderCodex();
      renderTdBar();
    };
    tradeSellList.appendChild(card);
  }

  const wantedWrap = document.createElement('div');
  wantedWrap.style.marginTop = '10px';
  wantedWrap.innerHTML = '<p class="muted">发布求购</p>';
  const sel = document.createElement('select');
  sel.style.cssText = 'padding:8px;border-radius:8px;background:#122018;color:#f4fff6';
  for (const el of ELEMENTS) {
    const o = document.createElement('option');
    o.value = el;
    o.textContent = EL_CN[el];
    sel.appendChild(o);
  }
  const priceIn = document.createElement('input');
  priceIn.type = 'number';
  priceIn.value = '25';
  const post = document.createElement('button');
  post.className = 'btn ghost';
  post.type = 'button';
  post.textContent = '发布求购';
  post.onclick = async () => {
    await api.postBuyWanted({ element: sel.value, maxPriceCandy: Number(priceIn.value) || 25 });
    toast('求购已发布');
    renderTrade();
  };
  wantedWrap.append(sel, priceIn, post);
  tradeSellList.appendChild(wantedWrap);
}

function renderStages() {
  stageGrid.innerHTML = '';
  for (const st of STAGES) {
    const card = document.createElement('div');
    card.className = `stage-card${state.stageId === st.id ? ' on' : ''}`;
    card.textContent = `${st.name}\n${st.waves}波`;
    card.onclick = () => {
      state.stageId = st.id;
      buildTd();
      renderStages();
      toast(`选择 ${st.name}`);
      refreshHud();
    };
    stageGrid.appendChild(card);
  }
}

async function renderLeaderboard() {
  leaderboardList.innerHTML = '<p class="muted">加载中…</p>';
  try {
    const res = await api.getLeaderboard();
    leaderboardList.innerHTML = '';
    let i = 1;
    for (const row of res.rows || []) {
      const div = document.createElement('div');
      div.className = 'list-row';
      div.innerHTML = `<strong>#${i}</strong> ${row.displayName} · 关${row.stageId} · 波${row.maxWave}`;
      leaderboardList.appendChild(div);
      i += 1;
    }
    const mine = state.maxWaveByStage[state.stageId] || 0;
    const me = document.createElement('p');
    me.className = 'muted';
    me.style.marginTop = '10px';
    me.textContent = `我的当前关 ${state.stageId} 最高波次 ${mine}`;
    leaderboardList.appendChild(me);
  } catch (e) {
    leaderboardList.innerHTML = `<p class="muted">${e.message}</p>`;
  }
}

async function renderLearn() {
  const stats = await api.getStats();
  mergeStatsIntoGameState(state, stats);
  refreshHud();
  learnStats.innerHTML = '';
  const chips = [
    ['稳定记忆', stats.fsrsStableRemembered],
    ['跟读', stats.videoShadowingCount],
    ['阅读连签', stats.readingCheckInStreakDays],
    ['今日弹珠', `${stats.practiceMarblesToday ?? 0}/${stats.practiceMarbleCap ?? DAILY_MARBLE_CAP}`],
  ];
  for (const [k, v] of chips) {
    const c = document.createElement('span');
    c.className = 'stat-chip';
    c.textContent = `${k}: ${v}`;
    learnStats.appendChild(c);
  }
  const link = await api.getPracticeDeepLink({ task: selectedPracticeTask });
  practiceLink.textContent = `${link.url}\n${link.hint || ''}`;

  learnStats.querySelectorAll('.task-btn').forEach((el) => el.remove());
  const taskWrap = document.createElement('div');
  taskWrap.style.cssText = 'display:flex;flex-wrap:wrap;gap:6px;margin-top:8px';
  for (const task of Object.keys(TASK_MARBLE_REWARD)) {
    const b = document.createElement('button');
    b.className = `btn ghost task-btn${selectedPracticeTask === task ? ' primary' : ''}`;
    b.type = 'button';
    b.textContent = `${task} +${TASK_MARBLE_REWARD[task]}`;
    b.onclick = async () => {
      selectedPracticeTask = task;
      renderLearn();
    };
    taskWrap.appendChild(b);
  }
  learnStats.appendChild(taskWrap);
}

async function checkUnlockModal() {
  const stats = state.apiStats || (await api.getStats());
  mergeStatsIntoGameState(state, stats);
  if (!unlockEligibility(stats)) return;
  const claims = stats.unlockClaims ?? 0;
  if (claims !== state.unlockClaimed) return;
  if (sessionStorage.getItem('forest_unlock_dismiss')) return;
  unlockModalText.textContent = `${unlockRuleText()} → 二选一：随机属性萌宠（绑定「${stats.selectedWordbookTitle || state.wordbookTitle}」）或 ${UNLOCK_CANDY_REWARD} 糖果`;
  unlockModal.classList.add('show');
}

function addPetFromUnlock(reward) {
  const pool = PET_DEFS.filter((d) => (reward.rare ? d.rare : !d.rare) && (d.element === reward.element || !reward.element));
  const def = pool.length ? pick(pool) : pick(PET_DEFS.filter((d) => !d.rare));
  const inst = {
    id: uid(),
    defId: def.id,
    level: reward.rare ? 2 : 1,
    wordbookId: reward.wordbookId || state.wordbookId,
    listed: false,
  };
  state.instances.push(inst);
  state.unlockClaimed += 1;
  toast(`新宠 ${def.emoji}${def.name} 绑定 ${inst.wordbookId}`);
  checkCollectionAward();
  renderCodex();
}

async function checkCollectionAward() {
  const byBook = {};
  for (const inst of ownedInstances()) {
    const book = inst.wordbookId || state.wordbookId;
    const def = defForInst(inst);
    if (!byBook[book]) byBook[book] = new Set();
    byBook[book].add(def.element);
  }
  for (const [book, els] of Object.entries(byBook)) {
    const res = await api.checkWordbookCollection({ wordbookId: book, ownedElements: [...els] });
    if (res.complete && res.marblesGranted) {
      state.marbles += res.marblesGranted;
      toast(`词书「${book}」五系集齐 · 弹珠 +${res.marblesGranted}`);
      refreshHud();
    }
  }
}

function hidePanels() {
  Object.values(panels).forEach((p) => p.classList.remove('show'));
  tdBar.classList.remove('show');
}

function setMode(next) {
  mode = next;
  hidePanels();
  rootPachinko.visible = next === 'pachinko';
  rootTd.visible = next === 'td';
  if (panels[next]) panels[next].classList.add('show');
  if (next === 'td') {
    tdBar.classList.add('show');
    renderTdBar();
    if (!td.slots.length) buildTd();
  }
  if (next === 'codex') renderCodex();
  if (next === 'trade') renderTrade();
  if (next === 'stages') renderStages();
  if (next === 'leaderboard') renderLeaderboard();
  if (next === 'learn') renderLearn();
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
  let bestD = 0.65;
  for (const s of td.slots) {
    const d = Math.hypot(s.x - p.x, s.y - p.y);
    if (d < bestD) { bestD = d; best = s; }
  }
  return best;
}

canvas.addEventListener('pointerdown', (ev) => {
  if (mode === 'pachinko') spawnMarble();
  else if (mode === 'td') {
    const slot = hitTdSlot(ev);
    if (slot) placeTowerAt(slot);
  }
});

btnPachinko.onclick = () => setMode('pachinko');
btnTd.onclick = () => setMode('td');
btnCodex.onclick = () => setMode('codex');
btnTrade.onclick = () => setMode('trade');
btnStages.onclick = () => setMode('stages');
btnLeaderboard.onclick = () => setMode('leaderboard');
btnLearn.onclick = () => setMode('learn');
btnShoot.onclick = () => {
  if (mode === 'pachinko') spawnMarble();
  else if (mode === 'td') startWave();
};
btnRestart.onclick = () => {
  if (!confirm('重置本地进度？')) return;
  state = defaultState();
  pachinko.marble = null;
  buildPachinko();
  buildTd();
  setMode('pachinko');
  toast('已重启');
  refreshHud();
  renderCodex();
};

btnSimPractice.onclick = async () => {
  const res = await api.completePractice({ task: selectedPracticeTask });
  if (!res.ok) {
    toast(res.reason === 'daily_cap' ? '今日弹珠已达上限' : '回调失败');
    return;
  }
  state.marbles = res.marbles;
  toast(`${res.task} 完成 · 弹珠 +${res.marblesGranted}`);
  refreshHud();
  renderLearn();
};

btnBoostUnlock.onclick = async () => {
  await api.devBoostUnlockStats();
  toast('Mock：解锁条件已满足');
  renderLearn();
  checkUnlockModal();
};

btnUnlockPet.onclick = async () => {
  const stats = state.apiStats || (await api.getStats());
  const res = await api.claimUnlockReward({
    choice: 'pet',
    wordbookId: stats.selectedWordbookId,
    wordbookTitle: stats.selectedWordbookTitle,
    rare: rarePetEligibility(stats),
  });
  if (res.ok) addPetFromUnlock(res.reward);
  unlockModal.classList.remove('show');
  mergeStatsIntoGameState(state, await api.getStats());
  refreshHud();
};

btnUnlockCandy.onclick = async () => {
  const res = await api.claimUnlockReward({ choice: 'candy' });
  if (res.ok) {
    state.candy += res.reward.amount;
    state.unlockClaimed += 1;
    toast(`糖果 +${res.reward.amount}`);
  }
  unlockModal.classList.remove('show');
  refreshHud();
};

btnUnlockDismiss.onclick = () => {
  sessionStorage.setItem('forest_unlock_dismiss', '1');
  unlockModal.classList.remove('show');
};

window.addEventListener('resize', resize);

async function boot() {
  const remote = await api.loadInventory();
  if (remote?.instances?.length) state = migrateState({ ...state, ...remote });
  const stats = await api.getStats();
  mergeStatsIntoGameState(state, stats);
  elApiMode.textContent = api.modeLabel();
  buildPachinko();
  buildTd();
  setMode('pachinko');
  resize();
  refreshHud();
  renderCodex();
  await checkUnlockModal();
  if (new URLSearchParams(location.search).get('simulatePractice')) {
    await api.completePractice({ task: 'fsrs_review' });
    state.marbles = (await api.getStats()).marbles;
    refreshHud();
  }
}

boot();

let last = performance.now();
function frame(now) {
  const dt = clamp((now - last) / 1000, 0, 0.05);
  last = now;
  if (toastT > 0) {
    toastT -= dt;
    if (toastT <= 0) elToast.classList.remove('show');
  }
  if (mode === 'pachinko') updatePachinko(dt);
  if (mode === 'td') updateTd(dt);
  rootPachinko.rotation.y = Math.sin(now * 0.0003) * 0.02;
  rootTd.rotation.y = Math.sin(now * 0.00028) * 0.018;
  renderer.render(scene, camera);
  requestAnimationFrame(frame);
}
requestAnimationFrame(frame);