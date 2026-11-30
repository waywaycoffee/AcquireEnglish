/** 宠塔目录 + 成长表（结构参考 the-lost-storm data/player.json · trade.json） */

export type ElementId = 'fire' | 'water' | 'grass' | 'rock' | 'elec';
export type Rarity = 'common' | 'rare';
export type SkillId = 'burn' | 'slow' | 'heal';

export interface PetDef {
  id: string;
  name: string;
  emoji: string;
  element: ElementId;
  skill: SkillId;
  rarity: Rarity;
  blurb: string;
  /** lost-storm 风格 baseStats */
  baseStats: {
    atk: number;
    aspd: number;
    hp: number;
    range: number;
  };
}

/** 火克草、草克水、水克火；岩抗火；电克草 */
export const BEATS: Partial<Record<ElementId, ElementId>> = {
  fire: 'grass',
  grass: 'water',
  water: 'fire',
  elec: 'grass',
};

export const EL_CN: Record<ElementId, string> = {
  fire: '火',
  water: '水',
  grass: '草',
  rock: '岩',
  elec: '电',
};

export const PET_CATALOG: PetDef[] = [
  {
    id: 'sparkFrog',
    name: '焰蛙',
    emoji: '🐸',
    element: 'fire',
    skill: 'burn',
    rarity: 'common',
    blurb: '灼烧',
    baseStats: { atk: 14, aspd: 1.1, hp: 90, range: 1.6 },
  },
  {
    id: 'dewMush',
    name: '露菇',
    emoji: '🍄',
    element: 'water',
    skill: 'slow',
    rarity: 'common',
    blurb: '减速',
    baseStats: { atk: 11, aspd: 0.95, hp: 100, range: 1.5 },
  },
  {
    id: 'leafCat',
    name: '叶猫',
    emoji: '🐱',
    element: 'grass',
    skill: 'heal',
    rarity: 'common',
    blurb: '治疗',
    baseStats: { atk: 10, aspd: 1.0, hp: 110, range: 1.4 },
  },
  {
    id: 'pebbleBug',
    name: '石虫',
    emoji: '🐛',
    element: 'rock',
    skill: 'slow',
    rarity: 'common',
    blurb: '岩甲',
    baseStats: { atk: 13, aspd: 0.85, hp: 130, range: 1.45 },
  },
  {
    id: 'voltPup',
    name: '电犬',
    emoji: '🐶',
    element: 'elec',
    skill: 'burn',
    rarity: 'common',
    blurb: '感电',
    baseStats: { atk: 15, aspd: 1.25, hp: 85, range: 1.7 },
  },
];

/** 每级成长（对齐 lost-storm perLevel add） */
export const PET_PER_LEVEL = [
  { stat: 'atk' as const, op: 'add' as const, value: 3.5 },
  { stat: 'aspd' as const, op: 'add' as const, value: 0.04 },
  { stat: 'hp' as const, op: 'add' as const, value: 12 },
];

export const RARITY_PRICE_MUL: Record<Rarity, number> = {
  common: 1,
  rare: 5,
};

export const INVENTORY_SIZE = 24;
export const UPGRADE_CANDY_BASE = 8;

export function petDef(id: string): PetDef {
  const d = PET_CATALOG.find((p) => p.id === id);
  if (!d) throw new Error(`unknown pet ${id}`);
  return d;
}

export function statsAtLevel(def: PetDef, level: number) {
  const lv = Math.max(1, level);
  let atk = def.baseStats.atk;
  let aspd = def.baseStats.aspd;
  let hp = def.baseStats.hp;
  for (let i = 1; i < lv; i++) {
    for (const row of PET_PER_LEVEL) {
      if (row.stat === 'atk') atk += row.value;
      if (row.stat === 'aspd') aspd += row.value;
      if (row.stat === 'hp') hp += row.value;
    }
  }
  return { atk, aspd, hp, range: def.baseStats.range };
}

export function upgradeCost(level: number): number {
  return UPGRADE_CANDY_BASE + level * 7;
}

export function elementMul(atk: ElementId, def: ElementId): number {
  if (BEATS[atk] === def) return 1.55;
  if (atk === 'fire' && def === 'rock') return 0.55; // 岩抗火
  if (BEATS[def] === atk) return 0.7;
  return 1;
}
