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

/**
 * 豆包交付文件名契约（见 assets/DOUBAO_BRIEF.md）。
 * 有图用图，没有自动回退几何体 / emoji / 旧 mock JPG。
 */
const ASSET = {
  bgTd: 'wg-td-bg',
  bgPachinko: 'wg-pachinko-bg',
  bgHub: 'wg-hub-bg',
  pets: {
    sparkFrog: 'wg-pet-sparkFrog',
    dewMush: 'wg-pet-dewMush',
    leafCat: 'wg-pet-leafCat',
    pebbleBug: 'wg-pet-pebbleBug',
    voltPup: 'wg-pet-voltPup',
  },
  mobSlime: 'wg-mob-slime',
  mobElite: 'wg-mob-slime-elite',
  uiCandy: 'wg-ui-candy',
  uiMarble: 'wg-ui-marble',
  uiShard: 'wg-ui-shard',
  uiShield: 'wg-ui-shield',
  portal: 'wg-td-portal',
  pedestal: 'wg-td-pedestal',
};

const texCache = new Map();
const urlCache = new Map(); // basename -> resolved url or ''

function assetCandidates(basename) {
  return [`./assets/${basename}.png`, `./assets/${basename}.jpg`, `./assets/${basename}.webp`];
}

function probeAssetUrl(basename) {
  if (urlCache.has(basename)) return Promise.resolve(urlCache.get(basename));
  const list = assetCandidates(basename);
  return (async () => {
    for (const url of list) {
      try {
        const ok = await new Promise((resolve) => {
          const img = new Image();
          img.onload = () => resolve(true);
          img.onerror = () => resolve(false);
          img.src = url;
        });
        if (ok) {
          urlCache.set(basename, url);
          return url;
        }
      } catch (_) {}
    }
    urlCache.set(basename, '');
    return '';
  })();
}

async function loadTexture(basename) {
  if (texCache.has(basename)) return texCache.get(basename);
  const url = await probeAssetUrl(basename);
  if (!url) {
    texCache.set(basename, null);
    return null;
  }
  const loader = new THREE.TextureLoader();
  const tex = await new Promise((resolve) => {
    loader.load(
      url,
      (t) => {
        t.colorSpace = THREE.SRGBColorSpace;
        resolve(t);
      },
      undefined,
      () => resolve(null),
    );
  });
  texCache.set(basename, tex);
  return tex;
}

function spriteFromTex(tex, w, h) {
  const mat = new THREE.SpriteMaterial({
    map: tex,
    transparent: true,
    depthWrite: false,
  });
  const sp = new THREE.Sprite(mat);
  sp.scale.set(w, h, 1);
  return sp;
}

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
  const key = ASSET.pets[def.id];
  const tex = key ? texCache.get(key) : null;
  if (tex) {
    const sp = spriteFromTex(tex, 1.05, 1.05);
    sp.position.y = 0.35;
    g.add(sp);
    return g;
  }
  const col = EL_COLOR[def.element];
  const body = new THREE.Mesh(new THREE.CapsuleGeometry(0.26, 0.3, 5, 10), toonMat(col, col));
  body.position.y = 0.05;
  g.add(body);
  addCuteFace(g);
  return g;
}

function mobMesh(elite = false) {
  const key = elite ? ASSET.mobElite : ASSET.mobSlime;
  const tex = texCache.get(key);
  if (tex) {
    const g = new THREE.Group();
    const sp = spriteFromTex(tex, elite ? 0.85 : 0.72, elite ? 0.85 : 0.72);
    g.add(sp);
    return g;
  }
  return slimeMesh(elite ? 0xce93d8 : EL_COLOR.grass);
}

const wrap = document.getElementById('stage-wrap');
const canvas = document.getElementById('c');
const fxLayer = document.getElementById('fx-layer');
const waveBar = document.getElementById('wave-bar');
const waveLabel = document.getElementById('wave-label');
const waveFillIn = document.getElementById('wave-fill-in');
const enemyCountEl = document.getElementById('enemy-count');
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
const btnDailyMission = document.getElementById('btnDailyMission');
const btnBoostUnlock = document.getElementById('btnBoostUnlock');
const btnUnlockPet = document.getElementById('btnUnlockPet');
const btnUnlockCandy = document.getElementById('btnUnlockCandy');
const btnUnlockDismiss = document.getElementById('btnUnlockDismiss');

const navBtns = {
  pachinko: btnPachinko,
  td: btnTd,
  codex: btnCodex,
  trade: btnTrade,
  stages: btnStages,
  leaderboard: btnLeaderboard,
  learn: btnLearn,
};

let mode = 'pachinko';
let toastT = 0;
let selectedPracticeTask = 'fsrs_review';

const renderer = new THREE.WebGLRenderer({ canvas, antialias: true, alpha: true });
renderer.setPixelRatio(Math.min(devicePixelRatio || 1, 1.5));
renderer.outputColorSpace = THREE.SRGBColorSpace;
const scene = new THREE.Scene();
scene.background = null;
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

function toast(msg, juicy = false) {
  elToast.textContent = msg;
  elToast.classList.toggle('juicy', juicy);
  elToast.classList.add('show');
  toastT = juicy ? 2.1 : 1.6;
}

const juice = {
  pegFlashT: 0,
  slotGlow: null,
  previewGhost: null,
  previewSlot: null,
  elementalFlash: 0,
  flashColor: 0xffffff,
};

function screenShake() {
  wrap.classList.remove('shake');
  void wrap.offsetWidth;
  wrap.classList.add('shake');
}

function floatReward(text, xPct = 50, yPct = 45, color = '#ffb703') {
  const el = document.createElement('div');
  el.className = 'float-reward';
  el.textContent = text;
  el.style.left = `${xPct}%`;
  el.style.top = `${yPct}%`;
  el.style.color = color;
  fxLayer.appendChild(el);
  setTimeout(() => el.remove(), 950);
}

function flyCandyToHud(emoji, fromX, fromY) {
  const candyPill = document.querySelector('.pill.candy');
  if (!candyPill) return;
  const pr = candyPill.getBoundingClientRect();
  const wr = wrap.getBoundingClientRect();
  const el = document.createElement('div');
  el.className = 'fly-candy';
  el.textContent = emoji;
  el.style.left = `${fromX - wr.left}px`;
  el.style.top = `${fromY - wr.top}px`;
  el.style.setProperty('--tx', `${pr.left + pr.width / 2 - fromX}px`);
  el.style.setProperty('--ty', `${pr.top + pr.height / 2 - fromY}px`);
  fxLayer.appendChild(el);
  setTimeout(() => el.remove(), 700);
}

const sparkPool = [];
function getSparkMat(color) {
  let m = sparkPool.find((s) => s.color === color && !s.inUse);
  if (!m) {
    m = { color, mesh: new THREE.Mesh(new THREE.SphereGeometry(0.06, 6, 6), toonMat(color)), inUse: false };
    sparkPool.push(m);
  }
  m.inUse = true;
  return m;
}

const particles = [];
function burstParticles(x, y, color, n = 8, parent = rootPachinko) {
  for (let i = 0; i < n; i++) {
    const sm = getSparkMat(color);
    const p = sm.mesh;
    p.position.set(x, y, 0.15);
    parent.add(p);
    particles.push({
      mesh: p,
      parent,
      vx: rand(-3, 3),
      vy: rand(1, 4),
      life: rand(0.25, 0.55),
      spark: sm,
    });
  }
}

function updateParticles(dt) {
  for (const p of particles) {
    p.life -= dt;
    p.vy -= 9 * dt;
    p.mesh.position.x += p.vx * dt;
    p.mesh.position.y += p.vy * dt;
    p.mesh.scale.setScalar(Math.max(0.1, p.life * 2));
    if (p.life <= 0) {
      p.parent.remove(p.mesh);
      p.spark.inUse = false;
      p.dead = true;
    }
  }
  for (let i = particles.length - 1; i >= 0; i--) {
    if (particles[i].dead) particles.splice(i, 1);
  }
}

function setSceneBackdrop(sceneKey) {
  wrap.dataset.scene = sceneKey;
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
    ? (state.marbles <= 0
        ? '弹珠用完了 · 去完成今日学习领保底，或先打塔防（不耗弹珠）'
        : '学习产弹珠 · 抽奖得糖果/碎片（不自动恢复）')
    : mode === 'td'
      ? `${stage.name} · 选萌宠点空地 · 克制：火→草→水→火，电→草，岩抗火`
      : mode === 'learn'
        ? `每日弹珠上限 mock ${DAILY_MARBLE_CAP} · ${unlockRuleText()}`
        : '糖果=爱快学习积分 · 升级与交易均耗糖果';
  saveState();
}

/* ---------- Pachinko ---------- */
const pachinko = { pegs: [], slots: [], marble: null, pegMeshes: [], lastSlotIdx: -1 };

function buildPachinko() {
  while (rootPachinko.children.length) rootPachinko.remove(rootPachinko.children[0]);
  pachinko.pegs = [];
  pachinko.slots = [];
  pachinko.pegMeshes = [];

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
      pachinko.pegMeshes.push(peg);
    }
  }
  pachinko.lastSlotIdx = -1;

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
    pachinko.slots.push({ x, w: slotW * 0.9, mesh, idx: i, ...r });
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
  pachinko.marble = { mesh: ball, x, y: 10.35, vx: rand(-0.55, 0.55), vy: -0.2, r: 0.22, pegHits: 0 };
  burstParticles(x, 10.35, 0xe3f2fd, 5);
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
  m.vx += rand(-0.42, 0.42);
  m.pegHits = (m.pegHits || 0) + 1;
  juice.pegFlashT = 0.08;
  burstParticles(peg.x, peg.y, 0xfff9c4, 3);
  if (m.pegHits % 4 === 0) m.vy += rand(0.4, 0.9);
}

function grantSlotReward(slot) {
  screenShake();
  const rect = canvas.getBoundingClientRect();
  const sx = rect.left + rect.width * (0.5 + slot.x / 8.2);
  const sy = rect.top + rect.height * 0.78;
  if (slot.mesh) {
    slot.mesh.scale.set(1.25, 1.25, 1.35);
    setTimeout(() => slot.mesh?.scale?.set(1, 1, 1), 320);
    burstParticles(slot.x, 0.55, slot.color, 14);
  }
  if (slot.kind === 'candy') {
    state.candy += slot.amount;
    toast(`糖果 +${slot.amount}`, true);
    floatReward(`+${slot.amount} 🍬`, 48, 52, '#ffb703');
    for (let i = 0; i < Math.min(slot.amount, 4); i++) {
      setTimeout(() => flyCandyToHud('🍬', sx + rand(-20, 20), sy), i * 90);
    }
  } else {
    state.petShards += slot.amount;
    toast(`碎片 +${slot.amount}`, true);
    floatReward(`+${slot.amount} ✨`, 48, 52, '#a5d6a7');
    flyCandyToHud('✨', sx, sy);
    if (state.petShards >= SHARD_CRAFT) {
      state.petShards -= SHARD_CRAFT;
      const def = pick(PET_DEFS.filter((d) => !d.rare));
      const inst = { id: uid(), defId: def.id, level: 1, wordbookId: state.wordbookId, listed: false };
      state.instances.push(inst);
      toast(`碎片合成 ${def.emoji}${def.name}`, true);
      screenShake();
      checkCollectionAward();
    }
  }
  refreshHud();
  renderCodex();
}

function updatePachinko(dt) {
  if (juice.pegFlashT > 0) {
    juice.pegFlashT -= dt;
    const s = 1 + juice.pegFlashT * 2.5;
    for (const peg of pachinko.pegMeshes) peg.scale.setScalar(s);
  } else {
    for (const peg of pachinko.pegMeshes) peg.scale.setScalar(1);
  }
  const m = pachinko.marble;
  if (!m) {
    if (juice.slotGlow?.mesh) juice.slotGlow.mesh.scale.set(1, 1, 1);
    return;
  }
  m.vy -= 16 * dt;
  m.vx *= 0.996;
  m.x += m.vx * dt;
  m.y += m.vy * dt;
  if (m.x - m.r < -3.5) { m.x = -3.5 + m.r; m.vx = Math.abs(m.vx) * 0.78; }
  if (m.x + m.r > 3.5) { m.x = 3.5 - m.r; m.vx = -Math.abs(m.vx) * 0.78; }
  for (const peg of pachinko.pegs) resolvePeg(m, peg);
  m.mesh.position.set(m.x, m.y, 0);
  let nearIdx = 0;
  let nearD = Infinity;
  for (const s of pachinko.slots) {
    const d = Math.abs(m.x - s.x);
    if (d < nearD) { nearD = d; nearIdx = s.idx ?? 0; }
    const pulse = d < s.w * 0.55 ? 1.08 + Math.sin(performance.now() * 0.012) * 0.06 : 1;
    s.mesh.scale.set(pulse, pulse, pulse);
  }
  if (nearIdx !== pachinko.lastSlotIdx && m.y < 3.5) {
    pachinko.lastSlotIdx = nearIdx;
    const slot = pachinko.slots[nearIdx];
    if (slot) floatReward(slot.label, 50, 58, '#fff9c4');
  }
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
  pressureGlow: null,
};

function updateWaveHud() {
  if (mode !== 'td') {
    waveBar.classList.remove('show', 'pressure');
    return;
  }
  waveBar.classList.add('show');
  const st = currentStage();
  const progress = td.maxWaves ? (td.wave / td.maxWaves) * 100 : 0;
  waveLabel.textContent = `波 ${td.wave}/${td.maxWaves} · ${st.name}`;
  waveFillIn.style.width = `${progress}%`;
  const alive = td.enemies.length;
  const pending = td.spawnLeft;
  enemyCountEl.textContent = `👾 ${alive}${pending > 0 ? `+${pending}` : ''}`;
  const pressure = alive + pending >= 6 || td.baseHp < 35;
  waveBar.classList.toggle('pressure', pressure);
  if (td.pressureGlow) {
    td.pressureGlow.visible = pressure;
    td.pressureGlow.material.opacity = 0.12 + Math.sin(performance.now() * 0.008) * 0.05;
  }
}

function clearPlacementPreview() {
  if (juice.previewGhost) {
    rootTd.remove(juice.previewGhost);
    juice.previewGhost = null;
  }
  juice.previewSlot = null;
}

function showPlacementPreview(slot) {
  if (!slot || slot.occupied || !td.selectedInstId) {
    clearPlacementPreview();
    return;
  }
  if (juice.previewSlot === slot && juice.previewGhost) return;
  juice.previewSlot = slot;
  const inst = state.instances.find((i) => i.id === td.selectedInstId);
  if (!inst) return;
  const def = defForInst(inst);
  clearPlacementPreview();
  const g = petMesh(def);
  g.position.set(slot.x, slot.y, 0.35);
  g.traverse((o) => {
    if (o.material) {
      o.material = o.material.clone();
      o.material.transparent = true;
      o.material.opacity = 0.45;
    }
  });
  rootTd.add(g);
  juice.previewGhost = g;
  const ring = new THREE.Mesh(
    new THREE.RingGeometry(0.42, 0.52, 24),
    new THREE.MeshBasicMaterial({ color: EL_COLOR[def.element], transparent: true, opacity: 0.55 }),
  );
  ring.position.set(slot.x, slot.y, 0.05);
  g.add(ring);
}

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
  ground.material.transparent = true;
  ground.material.opacity = 0.72;
  ground.position.set(0, 5, -0.55);
  rootTd.add(ground);

  const pressurePlane = new THREE.Mesh(
    new THREE.PlaneGeometry(10.2, 12.2),
    new THREE.MeshBasicMaterial({ color: 0xff5a5f, transparent: true, opacity: 0 }),
  );
  pressurePlane.position.set(0, 5, -0.48);
  rootTd.add(pressurePlane);
  td.pressureGlow = pressurePlane;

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

  const portalTex = texCache.get(ASSET.portal);
  if (portalTex) {
    const gate = spriteFromTex(portalTex, 1.4, 1.4);
    gate.position.copy(td.path[0]);
    rootTd.add(gate);
  } else {
    const gate = slimeMesh(0x81c784);
    gate.position.copy(td.path[0]);
    rootTd.add(gate);
  }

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
  const pedTex = texCache.get(ASSET.pedestal);
  for (const [x, y] of candidates) {
    if (pedTex) {
      const pad = spriteFromTex(pedTex, 0.95, 0.6);
      pad.position.set(x, y, 0.02);
      rootTd.add(pad);
      td.slots.push({ x, y, occupied: false, mesh: pad });
    } else {
      const pad = new THREE.Mesh(new THREE.CylinderGeometry(0.4, 0.4, 0.1, 14), toonMat(0xe1bee7));
      pad.rotation.x = Math.PI / 2;
      pad.position.set(x, y, 0);
      rootTd.add(pad);
      td.slots.push({ x, y, occupied: false, mesh: pad });
    }
  }
}

async function preloadDoubaoAssets() {
  const keys = [
    ASSET.bgTd, ASSET.bgPachinko, ASSET.bgHub,
    ...Object.values(ASSET.pets),
    ASSET.mobSlime, ASSET.mobElite,
    ASSET.uiCandy, ASSET.uiMarble, ASSET.uiShard, ASSET.uiShield,
    ASSET.portal, ASSET.pedestal,
  ];
  await Promise.all(keys.map((k) => loadTexture(k)));
}

async function applySceneBackgrounds() {
  const layer = document.getElementById('bg-layer');
  if (!layer) return;
  const map = {
    pachinko: ASSET.bgPachinko,
    td: ASSET.bgTd,
    hub: ASSET.bgHub,
  };
  // CSS still has jpg fallbacks; override when Doubao png/jpg exists
  for (const [scene, base] of Object.entries(map)) {
    const url = await probeAssetUrl(base);
    if (!url) continue;
    const style = document.createElement('style');
    style.textContent = `#stage-wrap[data-scene="${scene}"] #bg-layer{background-image:url('${url}')!important;opacity:0.55}`;
    document.head.appendChild(style);
  }
}

function applyHudIcons() {
  const pills = [
    ['.pill.candy', ASSET.uiCandy, '🍬'],
    ['.pill.marble', ASSET.uiMarble, '⚪'],
    ['.pill.shard', ASSET.uiShard, '✨'],
  ];
  for (const [sel, base, emoji] of pills) {
    const el = document.querySelector(sel);
    if (!el) continue;
    const url = urlCache.get(base) || '';
    if (!url || el.dataset.iconApplied) continue;
    el.dataset.iconApplied = '1';
    const span = el.querySelector('span');
    el.replaceChildren();
    const img = document.createElement('img');
    img.src = url;
    img.width = 18;
    img.height = 18;
    img.alt = emoji;
    img.style.cssText = 'vertical-align:-3px;margin-right:4px';
    el.appendChild(img);
    if (span) el.appendChild(span);
  }
}

function avatarHtml(def) {
  const key = ASSET.pets[def.id];
  const url = key ? urlCache.get(key) : '';
  if (url) {
    return `<img class="avatar" src="${url}" alt="${def.name}" width="48" height="48" style="border-radius:14px;object-fit:contain;background:rgba(255,255,255,.06)"/>`;
  }
  return `<div class="avatar el-${def.element}">${def.emoji}</div>`;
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
    const face = ASSET.pets[def.id] && urlCache.get(ASSET.pets[def.id])
      ? `<img src="${urlCache.get(ASSET.pets[def.id])}" width="28" height="28" alt="" style="display:block;margin:0 auto 2px;object-fit:contain"/>`
      : `${def.emoji}<br>`;
    b.innerHTML = `${face}${def.name}<br>Lv${inst.level}`;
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
  td.spawnCd = 0.08;
  toast(`第 ${td.wave}/${td.maxWaves} 波`, true);
  screenShake();
  updateWaveHud();
}

function spawnEnemy() {
  const el = pick(ELEMENTS);
  const elite = td.wave >= 4 && Math.random() < 0.28;
  const slime = mobMesh(elite);
  slime.position.copy(td.path[0]);
  rootTd.add(slime);
  const st = currentStage();
  const hp = (24 + td.wave * 9) * st.hpMul * (elite ? 1.35 : 1);
  td.enemies.push({
    mesh: slime,
    element: el,
    hp,
    maxHp: hp,
    speed: (1 + td.wave * 0.07) * (elite ? 1.2 : 1),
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
  toast(`通关 +${st.reward} 糖果`, true);
  screenShake();
  floatReward(`通关 +${st.reward} 🍬`, 50, 40);
  await api.postLeaderboardScore({
    displayName: state.displayName,
    maxWave: best,
    stageId: state.stageId,
    stageProgress: state.stageId,
  });
  // 教学关首通软引导：回一点弹珠，不强迫先抽奖
  if (state.stageId === 1) {
    const tut = await api.claimTdTutorialMarble();
    if (tut.ok && tut.marblesGranted) {
      state.marbles = tut.marbles;
      toast(tut.message || '教学关 · 弹珠 +1', true);
      floatReward('弹珠 +1', 50, 48);
    }
  }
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
  burstParticles(slot.x, slot.y, EL_COLOR[def.element], 10, rootTd);
  screenShake();
  clearPlacementPreview();
  toast(`${def.emoji} 上阵 · ${EL_CN[def.element]}系`, true);
  renderTdBar();
}

function updateTd(dt) {
  if (mode !== 'td') return;
  const st = currentStage();

  if (td.running && td.spawnLeft > 0) {
    td.spawnCd -= dt;
    if (td.spawnCd <= 0) {
      spawnEnemy();
      td.spawnLeft -= 1;
      td.spawnCd = clamp(0.55 - td.wave * 0.03, 0.28, 0.55);
    }
  }
  updateWaveHud();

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
      screenShake();
      burstParticles(e.mesh.position.x, e.mesh.position.y, 0xff5a5f, 6, rootTd);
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
      burstParticles(e.mesh.position.x, e.mesh.position.y, EL_COLOR[e.element], 5, rootTd);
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
      const mul = elementMul(tw.def.element, target.element);
      const dmg = petAtk(tw.inst.level, tw.inst) * mul;
      const bolt = new THREE.Mesh(new THREE.SphereGeometry(0.09, 8, 8), toonMat(EL_COLOR[tw.def.element]));
      bolt.position.set(tw.x, tw.y, 0.4);
      rootTd.add(bolt);
      td.projectiles.push({ mesh: bolt, target, speed: 9.5, dmg, skill: tw.def.skill, element: tw.def.element, mul });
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
      const m = p.mul ?? 1;
      if (m >= 1.5) {
        burstParticles(tp.x, tp.y, EL_COLOR[p.element], 7, rootTd);
        floatReward('克制!', 50 + tp.x * 5, 35 - tp.y * 2, '#80ed99');
      } else if (m < 0.8) {
        floatReward('抵抗', 50 + tp.x * 5, 35 - tp.y * 2, '#9bb6a4');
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
    state.candy += 3 + td.wave;
    const best = Math.max(state.maxWaveByStage[state.stageId] || 0, td.wave);
    state.maxWaveByStage[state.stageId] = best;
    if (td.wave >= td.maxWaves) {
      td.won = true;
      finishStage();
    } else {
      toast(`波次清除 · 最高 ${best}`, true);
      screenShake();
      floatReward(`+${3 + td.wave} 🍬`, 50, 38);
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
      ${avatarHtml(def)}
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
    card.innerHTML = `${avatarHtml(def)}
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
  setSceneBackdrop(next === 'pachinko' ? 'pachinko' : next === 'td' ? 'td' : 'hub');
  Object.entries(navBtns).forEach(([k, btn]) => btn?.classList.toggle('active', k === next));
  if (next !== 'td') clearPlacementPreview();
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
  updateWaveHud();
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

canvas.addEventListener('pointermove', (ev) => {
  if (mode !== 'td' || !td.selectedInstId) return;
  const slot = hitTdSlot(ev);
  showPlacementPreview(slot);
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
    toast(
      res.reason === 'daily_cap'
        ? (res.hint || '过程奖已达上限 · 去领日课保底')
        : '回调失败',
    );
    return;
  }
  state.marbles = res.marbles;
  toast(`${res.task} 完成 · 弹珠 +${res.marblesGranted}`);
  refreshHud();
  renderLearn();
};

btnDailyMission.onclick = async () => {
  const res = await api.completeDailyMission();
  if (!res.ok) {
    toast(res.reason === 'already_claimed' ? '今日日课弹珠已领过' : '领取失败');
    return;
  }
  state.marbles = res.marbles;
  toast(res.message || '日课完成 · 弹珠 +1', true);
  floatReward('日课 ⚪+1', 50, 42);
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
  await preloadDoubaoAssets();
  await applySceneBackgrounds();
  applyHudIcons();

  const remote = await api.loadInventory();
  if (remote?.instances?.length) state = migrateState({ ...state, ...remote });
  const stats = await api.getStats();
  mergeStatsIntoGameState(state, stats);
  elApiMode.textContent = api.modeLabel();

  // 新手礼包：对齐塔塔「初始资源」，避免一进门零弹珠卡死抽奖体验
  const starter = await api.claimStarterPack();
  if (starter.ok && starter.marblesGranted) {
    state.marbles = starter.marbles;
    toast(starter.message || `新手礼包 · 弹珠 +${starter.marblesGranted}`, true);
  } else {
    state.marbles = (await api.getStats()).marbles;
  }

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
let renderLoopId = null;
let renderDisposed = false;

function frame(now) {
  renderLoopId = null;
  if (renderDisposed || document.hidden) return;
  const dt = clamp((now - last) / 1000, 0, 0.05);
  last = now;
  if (toastT > 0) {
    toastT -= dt;
    if (toastT <= 0) elToast.classList.remove('show');
  }
  if (mode === 'pachinko') updatePachinko(dt);
  if (mode === 'td') updateTd(dt);
  updateParticles(dt);
  if (juice.previewGhost) {
    juice.previewGhost.rotation.z = Math.sin(now * 0.005) * 0.08;
  }
  rootPachinko.rotation.y = Math.sin(now * 0.0003) * 0.02;
  rootTd.rotation.y = Math.sin(now * 0.00028) * 0.018;
  renderer.render(scene, camera);
  renderLoopId = requestAnimationFrame(frame);
}

function startRenderLoop() {
  if (renderDisposed || document.hidden) return;
  if (renderLoopId != null) return;
  last = performance.now();
  renderLoopId = requestAnimationFrame(frame);
}

function stopRenderLoop() {
  if (renderLoopId != null) {
    cancelAnimationFrame(renderLoopId);
    renderLoopId = null;
  }
}

function disposeRender() {
  renderDisposed = true;
  stopRenderLoop();
  try {
    renderer.dispose();
    const gl = renderer.getContext?.();
    gl?.getExtension?.('WEBGL_lose_context')?.loseContext?.();
  } catch (_) {}
}

document.addEventListener('visibilitychange', () => {
  if (document.hidden) stopRenderLoop();
  else startRenderLoop();
});

window.AcquireForestGuard = {
  pause: stopRenderLoop,
  resume: startRenderLoop,
  dispose: disposeRender,
};

startRenderLoop();