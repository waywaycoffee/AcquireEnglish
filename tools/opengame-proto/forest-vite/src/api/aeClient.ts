/**
 * 爱快英语联动 API — 游戏侧不实现 FSRS，只读 stats / 回调发弹珠。
 * 路径与 forest-white 定稿对齐，便于 ECS 落地。
 */

export interface AeStats {
  selectedWordbookId: string;
  selectedWordbookTitle: string;
  fsrsStableRemembered: number;
  videoShadowingCount: number;
  readingCheckInStreakDays: number;
  marbles: number;
  marblesCap: number;
  candy: number;
  petShards: number;
  unlockClaims: number;
}

const MOCK_KEY = 'forest_vite_ae_mock_v1';
const STARTER_MARBLES = 8;
const DAILY_MISSION_MARBLE = 1;

function today(): string {
  return new Date().toISOString().slice(0, 10);
}

function useMock(): boolean {
  const q = new URLSearchParams(location.search);
  if (q.get('mock') === '0') return false;
  if (q.get('mock') === '1') return true;
  return !q.get('apiBase');
}

function apiBase(): string {
  return (new URLSearchParams(location.search).get('apiBase') || '').replace(/\/$/, '');
}

async function http<T>(method: string, path: string, body?: unknown): Promise<T> {
  const res = await fetch(`${apiBase()}${path}`, {
    method,
    headers: body ? { 'Content-Type': 'application/json' } : undefined,
    body: body ? JSON.stringify(body) : undefined,
    credentials: 'include',
  });
  if (!res.ok) throw new Error(`${res.status} ${path}`);
  return res.json() as Promise<T>;
}

function mockStats(): AeStats & { starterClaimed: boolean; dailyDay: string } {
  const raw = localStorage.getItem(MOCK_KEY);
  if (raw) return JSON.parse(raw);
  const init = {
    selectedWordbookId: 'cet4_core',
    selectedWordbookTitle: '四级核心词',
    fsrsStableRemembered: 12,
    videoShadowingCount: 8,
    readingCheckInStreakDays: 1,
    marbles: 0,
    marblesCap: 24,
    candy: 24,
    petShards: 0,
    unlockClaims: 0,
    starterClaimed: false,
    dailyDay: '',
  };
  localStorage.setItem(MOCK_KEY, JSON.stringify(init));
  return init;
}

function saveMock(s: ReturnType<typeof mockStats>): void {
  localStorage.setItem(MOCK_KEY, JSON.stringify(s));
}

export function unlockEligible(s: AeStats): boolean {
  return (
    s.fsrsStableRemembered >= 50 ||
    s.videoShadowingCount >= 30 ||
    s.readingCheckInStreakDays >= 3
  );
}

export class AeClient {
  readonly mock = useMock();

  modeLabel(): string {
    return this.mock ? 'mock' : 'live';
  }

  async getStats(): Promise<AeStats> {
    if (this.mock) {
      const s = mockStats();
      const { starterClaimed: _a, dailyDay: _b, ...rest } = s;
      return rest;
    }
    return http('GET', '/api/game/forest/stats');
  }

  async claimStarterPack(): Promise<{ marblesGranted: number; marbles: number; message?: string }> {
    if (this.mock) {
      const s = mockStats();
      if (s.starterClaimed) return { marblesGranted: 0, marbles: s.marbles };
      s.starterClaimed = true;
      s.marbles = Math.min(s.marblesCap, s.marbles + STARTER_MARBLES);
      saveMock(s);
      return {
        marblesGranted: STARTER_MARBLES,
        marbles: s.marbles,
        message: `新手礼包 · 弹珠 +${STARTER_MARBLES}`,
      };
    }
    return http('POST', '/api/game/forest/starter/claim', {});
  }

  async completeDailyMission(): Promise<{ ok: boolean; marblesGranted: number; marbles: number; reason?: string }> {
    if (this.mock) {
      const s = mockStats();
      if (s.dailyDay === today()) {
        return { ok: false, marblesGranted: 0, marbles: s.marbles, reason: 'already_claimed' };
      }
      s.dailyDay = today();
      s.marbles = Math.min(s.marblesCap, s.marbles + DAILY_MISSION_MARBLE);
      saveMock(s);
      return { ok: true, marblesGranted: DAILY_MISSION_MARBLE, marbles: s.marbles };
    }
    return http('POST', '/api/game/forest/daily-mission/complete', {});
  }

  async completePractice(task: string): Promise<{ ok: boolean; marblesGranted: number; marbles: number }> {
    if (this.mock) {
      const s = mockStats();
      const gain = 1;
      s.marbles = Math.min(s.marblesCap, s.marbles + gain);
      saveMock(s);
      return { ok: true, marblesGranted: gain, marbles: s.marbles };
    }
    return http('POST', '/api/game/forest/practice/complete', { task, sessionId: crypto.randomUUID() });
  }

  async deployReport(payload: {
    instanceId: string;
    defId: string;
    wordbookId: string;
    stageId: number;
    wave: number;
  }): Promise<void> {
    if (this.mock) return;
    await http('POST', '/api/game/forest/pets/deploy-report', payload);
  }

  async postLeaderboard(payload: {
    displayName: string;
    maxWave: number;
    stageId: number;
  }): Promise<void> {
    if (this.mock) return;
    await http('POST', '/api/game/forest/leaderboard', payload);
  }

  async claimUnlock(choice: 'pet' | 'candy'): Promise<{
    ok: boolean;
    reward: { type: string; element?: string; wordbookId?: string; amount?: number };
  }> {
    if (this.mock) {
      const s = mockStats();
      s.unlockClaims += 1;
      if (choice === 'candy') {
        s.candy += 48;
        saveMock(s);
        return { ok: true, reward: { type: 'candy', amount: 48 } };
      }
      const els = ['fire', 'water', 'grass', 'rock', 'elec'] as const;
      const element = els[(Math.random() * els.length) | 0]!;
      saveMock(s);
      return {
        ok: true,
        reward: { type: 'pet', element, wordbookId: s.selectedWordbookId },
      };
    }
    return http('POST', '/api/game/forest/unlock/claim', { choice });
  }

  async boostUnlockMock(): Promise<void> {
    if (!this.mock) return;
    const s = mockStats();
    s.fsrsStableRemembered = 55;
    s.videoShadowingCount = 32;
    s.readingCheckInStreakDays = 3;
    saveMock(s);
  }
}
