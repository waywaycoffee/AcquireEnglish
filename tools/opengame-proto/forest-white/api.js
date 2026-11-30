/**
 * 森林守卫 × 爱快英语 · 玩法 API（定稿路径形态 + localStorage mock）
 *
 * 糖果 = 主站学习积分（唯一货币）。游戏侧不复刻 FSRS，只读 stats / 回调发弹珠。
 * Mock：默认离线可玩。接真服：?apiBase=https://host&mock=0
 */

const MOCK_KEY = 'forest_white_api_mock_v3';
const INVENTORY_KEY = 'forest_white_inventory_v3';
const PRACTICE_LOG_KEY = 'forest_practice_grants_v1';

/** 单项练习：轻量过程奖；日课完成另发保底 1（见 completeDailyMission） */
const TASK_MARBLE_REWARD = {
  fsrs_review: 1,
  word_checkin: 1,
  listen_choice: 1,
  sentence_shadowing: 1,
};

const DAILY_MARBLE_CAP = 8;
const STARTER_MARBLES = 8;
const DAILY_MISSION_MARBLE = 1;
const TD_TUTORIAL_MARBLE = 1;
const UNLOCK_CANDY_REWARD = 48;
const RARE_THRESH = { fsrsStableRemembered: 120, videoShadowingCount: 80 };

const DEFAULT_MOCK_STATS = {
  selectedWordbookId: 'cet4_core',
  selectedWordbookTitle: '四级核心词',
  fsrsStableRemembered: 12,
  videoShadowingCount: 8,
  readingCheckInStreakDays: 1,
  marbles: 0,
  marblesCap: 24,
  candy: 20,
  petShards: 0,
  unlockClaims: 0,
  starterPackClaimed: false,
  dailyMissionClaimedDay: '',
  tdTutorialMarbleClaimed: false,
  stageProgress: { maxStageCleared: 1, bests: {} },
};

function readJson(key, fallback) {
  try {
    const raw = localStorage.getItem(key);
    if (!raw) return fallback;
    return JSON.parse(raw);
  } catch {
    return fallback;
  }
}

function writeJson(key, val) {
  localStorage.setItem(key, JSON.stringify(val));
}

function apiBaseFromPage() {
  const q = new URLSearchParams(location.search);
  const base = q.get('apiBase') || localStorage.getItem('forest_api_base') || '';
  return base.replace(/\/$/, '');
}

function useMockFromPage() {
  const q = new URLSearchParams(location.search);
  if (q.get('mock') === '0') return false;
  if (q.get('mock') === '1') return true;
  return !apiBaseFromPage();
}

function todayKey() {
  return new Date().toISOString().slice(0, 10);
}

function practiceGrantsToday() {
  const log = readJson(PRACTICE_LOG_KEY, { day: todayKey(), total: 0, events: [] });
  if (log.day !== todayKey()) return { day: todayKey(), total: 0, events: [] };
  return log;
}

function addPracticeGrant(task, amount) {
  const log = practiceGrantsToday();
  log.total += amount;
  log.events.push({ task, amount, at: Date.now() });
  writeJson(PRACTICE_LOG_KEY, log);
  return log;
}

async function httpJson(method, path, body) {
  const base = apiBaseFromPage();
  const headers = { Accept: 'application/json' };
  if (body !== undefined) headers['Content-Type'] = 'application/json';
  const res = await fetch(`${base}${path}`, {
    method,
    headers,
    body: body !== undefined ? JSON.stringify(body) : undefined,
    credentials: 'include',
  });
  if (!res.ok) {
    const text = await res.text().catch(() => '');
    throw new Error(`API ${res.status} ${path}: ${text.slice(0, 120)}`);
  }
  return res.json();
}

function mockStore() {
  let m = readJson(MOCK_KEY, null);
  if (!m) {
    m = {
      stats: { ...DEFAULT_MOCK_STATS },
      leaderboard: [
        { playerId: 'demo_a', displayName: '林守卫·甲', maxWave: 12, stageId: 2 },
        { playerId: 'demo_b', displayName: '林守卫·乙', maxWave: 8, stageId: 1 },
      ],
      tradeSell: [
        {
          listingId: 'L_demo_1',
          sellerId: 'demo_b',
          sellerName: '林守卫·乙',
          defId: 'dewMush',
          element: 'water',
          level: 2,
          priceCandy: 25,
          wordbookId: 'daily_patterns',
        },
      ],
      tradeBuy: [
        {
          wantedId: 'W_demo_1',
          buyerId: 'demo_a',
          buyerName: '林守卫·甲',
          element: 'fire',
          maxPriceCandy: 30,
        },
      ],
      nextListing: 100,
      nextWanted: 100,
      collectionAwards: {},
    };
    writeJson(MOCK_KEY, m);
  }
  if (!m.tradeSell) {
    m.tradeSell = m.trade || [];
    delete m.trade;
    m.tradeBuy = m.tradeBuy || [];
    saveMock(m);
  }
  return m;
}

function saveMock(m) {
  writeJson(MOCK_KEY, m);
}

/** 解锁条件：满足任一即可弹出二选一 */
export function unlockEligibility(stats) {
  return (
    (stats.fsrsStableRemembered ?? 0) >= 50
    || (stats.videoShadowingCount ?? 0) >= 30
    || (stats.readingCheckInStreakDays ?? 0) >= 3
  );
}

export function rarePetEligibility(stats) {
  return (
    (stats.fsrsStableRemembered ?? 0) >= RARE_THRESH.fsrsStableRemembered
    && (stats.videoShadowingCount ?? 0) >= RARE_THRESH.videoShadowingCount
  );
}

export function unlockRuleText() {
  return '词书稳定≥50 · 跟读≥30 · 阅读连续3天 → 新宠或大额糖果';
}

export const API_PATHS = {
  stats: '/api/game/forest/stats',
  inventory: '/api/game/forest/inventory',
  leaderboardGet: '/api/game/forest/leaderboard',
  leaderboardPost: '/api/game/forest/leaderboard',
  tradeSellList: '/api/game/forest/trade/sell/list',
  tradeBuyList: '/api/game/forest/trade/buy/list',
  tradeSell: '/api/game/forest/trade/sell',
  tradeBuyFill: '/api/game/forest/trade/buy/fill',
  tradeWanted: '/api/game/forest/trade/wanted',
  deployReport: '/api/game/forest/pets/deploy-report',
  practiceLink: '/api/game/forest/practice/deep-link',
  practiceComplete: '/api/game/forest/practice/complete',
  unlockClaim: '/api/game/forest/unlock/claim',
  collectionCheck: '/api/game/forest/collection/wordbook',
};

export class ForestGameApi {
  constructor() {
    this.useMock = useMockFromPage();
    this.base = apiBaseFromPage();
  }

  modeLabel() {
    return this.useMock ? 'mock·离线' : `real·${this.base}`;
  }

  async getStats() {
    if (this.useMock) {
      const m = mockStore();
      const grants = practiceGrantsToday();
      return {
        ok: true,
        source: 'mock',
        ...m.stats,
        practiceMarblesToday: grants.total,
        practiceMarbleCap: DAILY_MARBLE_CAP,
        rareThreshold: RARE_THRESH,
      };
    }
    return httpJson('GET', API_PATHS.stats);
  }

  async saveInventory(payload) {
    if (this.useMock) {
      writeJson(INVENTORY_KEY, { ...payload, savedAt: Date.now() });
      const m = mockStore();
      m.stats.marbles = payload.marbles ?? m.stats.marbles;
      m.stats.candy = payload.candy ?? m.stats.candy;
      m.stats.petShards = payload.petShards ?? m.stats.petShards;
      saveMock(m);
      return { ok: true, source: 'mock' };
    }
    return httpJson('PUT', API_PATHS.inventory, payload);
  }

  async loadInventory() {
    if (this.useMock) {
      return readJson(INVENTORY_KEY, null);
    }
    return httpJson('GET', API_PATHS.inventory);
  }

  async patchMockStats(patch) {
    const m = mockStore();
    Object.assign(m.stats, patch);
    saveMock(m);
    return m.stats;
  }

  /**
   * 首次进入：新手礼包（弹珠），保证零进度也能立刻玩弹珠台。
   * 塔防本身不耗弹珠——即使礼包已花光仍可闯关。
   */
  async claimStarterPack() {
    if (this.useMock) {
      const m = mockStore();
      if (m.stats.starterPackClaimed) {
        return {
          ok: true,
          already: true,
          marblesGranted: 0,
          marbles: m.stats.marbles,
          source: 'mock',
        };
      }
      const cap = m.stats.marblesCap ?? 24;
      m.stats.starterPackClaimed = true;
      m.stats.marbles = Math.min(cap, (m.stats.marbles ?? 0) + STARTER_MARBLES);
      saveMock(m);
      return {
        ok: true,
        already: false,
        marblesGranted: STARTER_MARBLES,
        marbles: m.stats.marbles,
        message: `新手礼包 · 弹珠 +${STARTER_MARBLES}（塔防不耗弹珠）`,
        source: 'mock',
      };
    }
    return httpJson('POST', '/api/game/forest/starter/claim', {});
  }

  /**
   * 彻底完成「今日学习日课」→ 保底 +1 弹珠（每天一次）。
   * mock：勾选即视为日课完成；真服由主站 daily mission 状态校验。
   */
  async completeDailyMission() {
    if (this.useMock) {
      const m = mockStore();
      const today = todayKey();
      if (m.stats.dailyMissionClaimedDay === today) {
        return {
          ok: false,
          reason: 'already_claimed',
          marblesGranted: 0,
          marbles: m.stats.marbles,
          source: 'mock',
        };
      }
      const cap = m.stats.marblesCap ?? 24;
      m.stats.dailyMissionClaimedDay = today;
      m.stats.marbles = Math.min(
        cap,
        (m.stats.marbles ?? 0) + DAILY_MISSION_MARBLE,
      );
      saveMock(m);
      return {
        ok: true,
        marblesGranted: DAILY_MISSION_MARBLE,
        marbles: m.stats.marbles,
        message: '今日学习已完成 · 弹珠 +1',
        source: 'mock',
      };
    }
    return httpJson('POST', '/api/game/forest/daily-mission/complete', {});
  }

  /** 塔防教学关首通：软引导回弹珠台，不阻塞塔防。 */
  async claimTdTutorialMarble() {
    if (this.useMock) {
      const m = mockStore();
      if (m.stats.tdTutorialMarbleClaimed) {
        return { ok: true, already: true, marblesGranted: 0, marbles: m.stats.marbles, source: 'mock' };
      }
      const cap = m.stats.marblesCap ?? 24;
      m.stats.tdTutorialMarbleClaimed = true;
      m.stats.marbles = Math.min(cap, (m.stats.marbles ?? 0) + TD_TUTORIAL_MARBLE);
      saveMock(m);
      return {
        ok: true,
        already: false,
        marblesGranted: TD_TUTORIAL_MARBLE,
        marbles: m.stats.marbles,
        message: '教学关通关 · 弹珠 +1',
        source: 'mock',
      };
    }
    return httpJson('POST', '/api/game/forest/td/tutorial-marble', {});
  }

  /**
   * 完成练习回调发弹珠（单词打卡 / 听音 / 跟读 / FSRS）
   * 防刷：mock 每日过程奖上限 DAILY_MARBLE_CAP（不含新手礼包 / 日课保底）
   */
  async completePractice({ task = 'fsrs_review', sessionId = 'local' } = {}) {
    const marblesGranted = TASK_MARBLE_REWARD[task] ?? 1;
    if (this.useMock) {
      const grants = practiceGrantsToday();
      if (grants.total + marblesGranted > DAILY_MARBLE_CAP) {
        return {
          ok: false,
          reason: 'daily_cap',
          marblesGranted: 0,
          cap: DAILY_MARBLE_CAP,
          used: grants.total,
          hint: '过程奖已达上限 · 仍可领「今日日课完成」保底弹珠',
          source: 'mock',
        };
      }
      const m = mockStore();
      const cap = m.stats.marblesCap ?? 24;
      m.stats.marbles = Math.min(cap, (m.stats.marbles ?? 0) + marblesGranted);
      saveMock(m);
      addPracticeGrant(task, marblesGranted);
      return {
        ok: true,
        task,
        marblesGranted,
        marbles: m.stats.marbles,
        sessionId,
        source: 'mock',
      };
    }
    return httpJson('POST', API_PATHS.practiceComplete, { task, sessionId });
  }

  async getPracticeDeepLink({ task = 'fsrs_review' } = {}) {
    if (this.useMock) {
      const routes = {
        fsrs_review: 'acquireenglish://review/fsrs?forestReturn=1',
        word_checkin: 'acquireenglish://words/checkin?forestReturn=1',
        listen_choice: 'acquireenglish://listening/choice?forestReturn=1',
        sentence_shadowing: 'acquireenglish://shadowing/sentence?forestReturn=1',
      };
      return {
        ok: true,
        task,
        url: routes[task] || routes.fsrs_review,
        hint: '真机由爱快英语 WebView 打开；原型用下方模拟完成',
        source: 'mock',
      };
    }
    return httpJson('GET', `${API_PATHS.practiceLink}?task=${encodeURIComponent(task)}`);
  }

  async getLeaderboard({ stageId } = {}) {
    if (this.useMock) {
      const m = mockStore();
      let rows = [...m.leaderboard];
      if (stageId != null) rows = rows.filter((r) => r.stageId === stageId);
      rows.sort((a, b) => b.maxWave - a.maxWave || b.stageId - a.stageId);
      return { ok: true, rows, source: 'mock' };
    }
    const q = stageId != null ? `?stageId=${stageId}` : '';
    return httpJson('GET', `${API_PATHS.leaderboardGet}${q}`);
  }

  async postLeaderboardScore({ playerId, displayName, maxWave, stageId, stageProgress }) {
    if (this.useMock) {
      const m = mockStore();
      const row = {
        playerId: playerId || 'local_player',
        displayName: displayName || '我',
        maxWave,
        stageId,
        stageProgress: stageProgress ?? stageId,
      };
      const idx = m.leaderboard.findIndex((r) => r.playerId === row.playerId && r.stageId === stageId);
      if (idx >= 0) {
        m.leaderboard[idx].maxWave = Math.max(m.leaderboard[idx].maxWave, maxWave);
        m.leaderboard[idx].stageProgress = Math.max(m.leaderboard[idx].stageProgress ?? 0, row.stageProgress);
      } else {
        m.leaderboard.push(row);
      }
      m.leaderboard.sort((a, b) => b.maxWave - a.maxWave);
      const bests = m.stats.stageProgress?.bests || {};
      const prev = bests[stageId] || 0;
      bests[stageId] = Math.max(prev, maxWave);
      m.stats.stageProgress = { ...m.stats.stageProgress, bests };
      saveMock(m);
      return { ok: true, row, source: 'mock' };
    }
    return httpJson('POST', API_PATHS.leaderboardPost, {
      playerId,
      displayName,
      maxWave,
      stageId,
      stageProgress,
    });
  }

  async getTradeSellList() {
    if (this.useMock) {
      return { ok: true, listings: [...mockStore().tradeSell], source: 'mock' };
    }
    return httpJson('GET', API_PATHS.tradeSellList);
  }

  async getTradeBuyList() {
    if (this.useMock) {
      return { ok: true, wanted: [...mockStore().tradeBuy], source: 'mock' };
    }
    return httpJson('GET', API_PATHS.tradeBuyList);
  }

  async sellPetListing(payload) {
    if (this.useMock) {
      const m = mockStore();
      const listingId = `L_${m.nextListing++}`;
      m.tradeSell.push({ listingId, sellerId: 'local_player', sellerName: '我', ...payload });
      saveMock(m);
      return { ok: true, listingId, source: 'mock' };
    }
    return httpJson('POST', API_PATHS.tradeSell, payload);
  }

  async postBuyWanted({ element, maxPriceCandy, defId }) {
    if (this.useMock) {
      const m = mockStore();
      const wantedId = `W_${m.nextWanted++}`;
      m.tradeBuy.push({
        wantedId,
        buyerId: 'local_player',
        buyerName: '我',
        element,
        defId: defId || null,
        maxPriceCandy,
      });
      saveMock(m);
      return { ok: true, wantedId, source: 'mock' };
    }
    return httpJson('POST', API_PATHS.tradeWanted, { element, maxPriceCandy, defId });
  }

  async buySellListing({ listingId, buyerCandy }) {
    if (this.useMock) {
      const m = mockStore();
      const i = m.tradeSell.findIndex((t) => t.listingId === listingId);
      if (i < 0) throw new Error('listing_not_found');
      const row = m.tradeSell.splice(i, 1)[0];
      if (buyerCandy < row.priceCandy) throw new Error('insufficient_candy');
      return { ok: true, purchase: row, source: 'mock' };
    }
    return httpJson('POST', API_PATHS.tradeBuyFill, { listingId });
  }

  async fulfillWanted({ wantedId, instancePayload, sellerCandyGain }) {
    if (this.useMock) {
      const m = mockStore();
      const i = m.tradeBuy.findIndex((w) => w.wantedId === wantedId);
      if (i < 0) throw new Error('wanted_not_found');
      const row = m.tradeBuy.splice(i, 1)[0];
      return { ok: true, fulfilled: row, candy: sellerCandyGain ?? row.maxPriceCandy, purchase: instancePayload, source: 'mock' };
    }
    return httpJson('POST', `${API_PATHS.tradeBuyFill}?wanted=${wantedId}`, instancePayload);
  }

  async reportDeployedPet({ instanceId, defId, wordbookId, stageId, wave }) {
    const payload = { instanceId, defId, wordbookId, stageId, wave, at: new Date().toISOString() };
    if (this.useMock) {
      const reports = readJson('forest_deploy_reports', []);
      reports.push(payload);
      writeJson('forest_deploy_reports', reports.slice(-80));
      return { ok: true, queued: true, source: 'mock' };
    }
    return httpJson('POST', API_PATHS.deployReport, payload);
  }

  /** choice: 'pet' | 'candy' */
  async claimUnlockReward({ choice, wordbookId, wordbookTitle, rare }) {
    if (this.useMock) {
      const m = mockStore();
      if (!unlockEligibility(m.stats)) {
        return { ok: false, reason: 'not_eligible' };
      }
      m.stats.unlockClaims = (m.stats.unlockClaims ?? 0) + 1;
      if (choice === 'candy') {
        m.stats.candy = (m.stats.candy ?? 0) + UNLOCK_CANDY_REWARD;
        saveMock(m);
        return { ok: true, reward: { type: 'candy', amount: UNLOCK_CANDY_REWARD }, source: 'mock' };
      }
      const elements = ['fire', 'water', 'grass', 'rock', 'elec'];
      const element = elements[(Math.random() * elements.length) | 0];
      const useRare = rare && rarePetEligibility(m.stats);
      saveMock(m);
      return {
        ok: true,
        reward: {
          type: 'pet',
          element,
          rare: useRare,
          wordbookId: wordbookId || m.stats.selectedWordbookId,
          wordbookTitle: wordbookTitle || m.stats.selectedWordbookTitle,
        },
        source: 'mock',
      };
    }
    return httpJson('POST', API_PATHS.unlockClaim, { choice, wordbookId, rare });
  }

  /** 同词书集齐五系成就 → 奖励弹珠 */
  async checkWordbookCollection({ wordbookId, ownedElements }) {
    const need = ['fire', 'water', 'grass', 'rock', 'elec'];
    const have = new Set(ownedElements || []);
    const complete = need.every((e) => have.has(e));
    if (this.useMock) {
      const m = mockStore();
      const key = wordbookId || m.stats.selectedWordbookId;
      if (!complete) return { ok: true, complete: false, source: 'mock' };
      if (m.collectionAwards[key]) return { ok: true, complete: true, alreadyClaimed: true, source: 'mock' };
      m.collectionAwards[key] = Date.now();
      m.stats.marbles = Math.min(m.stats.marblesCap ?? 24, (m.stats.marbles ?? 0) + 4);
      saveMock(m);
      return { ok: true, complete: true, marblesGranted: 4, source: 'mock' };
    }
    return httpJson('POST', API_PATHS.collectionCheck, { wordbookId, ownedElements: [...have] });
  }

  async devBoostUnlockStats() {
    if (!this.useMock) throw new Error('mock_only');
    return this.patchMockStats({
      fsrsStableRemembered: 52,
      videoShadowingCount: 31,
      readingCheckInStreakDays: 3,
    });
  }

  async devBoostRareStats() {
    if (!this.useMock) throw new Error('mock_only');
    return this.patchMockStats({
      fsrsStableRemembered: 125,
      videoShadowingCount: 82,
    });
  }
}

export function mergeStatsIntoGameState(state, stats) {
  state.marbles = stats.marbles ?? state.marbles;
  state.marblesMax = stats.marblesCap ?? state.marblesMax;
  state.candy = stats.candy ?? state.candy;
  state.petShards = stats.petShards ?? state.petShards ?? 0;
  state.wordbookId = stats.selectedWordbookId ?? state.wordbookId;
  state.wordbookTitle = stats.selectedWordbookTitle ?? state.wordbookTitle;
  state.apiStats = stats;
  return state;
}

export {
  TASK_MARBLE_REWARD,
  DAILY_MARBLE_CAP,
  STARTER_MARBLES,
  DAILY_MISSION_MARBLE,
  TD_TUTORIAL_MARBLE,
  UNLOCK_CANDY_REWARD,
  RARE_THRESH,
};