import {
  INVENTORY_SIZE,
  PET_CATALOG,
  RARITY_PRICE_MUL,
  petDef,
  statsAtLevel,
  upgradeCost,
  type PetDef,
  type Rarity,
} from './catalog';

export interface PetInstance {
  id: string;
  defId: string;
  level: number;
  wordbookId: string;
  listed: boolean;
  listPrice?: number;
}

export interface TradeListing {
  listingId: string;
  sellerId: string;
  sellerName: string;
  defId: string;
  level: number;
  priceCandy: number;
  wordbookId: string;
  rarity: Rarity;
}

export interface PlayerBag {
  candy: number;
  marbles: number;
  shards: number;
  pets: PetInstance[];
  tradeSell: TradeListing[];
  maxWaveByStage: Record<number, number>;
  stageId: number;
  starterClaimed: boolean;
  dailyMissionDay: string;
  unlockClaimed: number;
  displayName: string;
  wordbookId: string;
  wordbookTitle: string;
}

const KEY = 'forest_vite_bag_v1';

function uid(): string {
  return `p_${Math.random().toString(36).slice(2, 10)}`;
}

export function defaultBag(): PlayerBag {
  const starter = PET_CATALOG[0]!;
  return {
    candy: 24,
    marbles: 0,
    shards: 0,
    pets: [
      {
        id: uid(),
        defId: starter.id,
        level: 1,
        wordbookId: 'cet4_core',
        listed: false,
      },
    ],
    tradeSell: [
      {
        listingId: 'L_demo',
        sellerId: 'npc',
        sellerName: '林守卫·乙',
        defId: 'dewMush',
        level: 2,
        priceCandy: 22,
        wordbookId: 'daily_patterns',
        rarity: 'common',
      },
    ],
    maxWaveByStage: {},
    stageId: 1,
    starterClaimed: false,
    dailyMissionDay: '',
    unlockClaimed: 0,
    displayName: '林守卫·我',
    wordbookId: 'cet4_core',
    wordbookTitle: '四级核心词',
  };
}

export function loadBag(): PlayerBag {
  try {
    const raw = localStorage.getItem(KEY);
    if (!raw) return defaultBag();
    return { ...defaultBag(), ...JSON.parse(raw) };
  } catch {
    return defaultBag();
  }
}

export function saveBag(bag: PlayerBag): void {
  localStorage.setItem(KEY, JSON.stringify(bag));
}

export function ownedPets(bag: PlayerBag): PetInstance[] {
  return bag.pets.filter((p) => !p.listed);
}

export function canAddPet(bag: PlayerBag): boolean {
  return bag.pets.length < INVENTORY_SIZE;
}

export function tryUpgrade(bag: PlayerBag, petId: string): string | null {
  const pet = bag.pets.find((p) => p.id === petId);
  if (!pet || pet.listed) return '不可升级';
  const cost = upgradeCost(pet.level);
  if (bag.candy < cost) return `糖果不足（需 ${cost}）`;
  bag.candy -= cost;
  pet.level += 1;
  saveBag(bag);
  return null;
}

export function listForSale(bag: PlayerBag, petId: string, price: number): string | null {
  const pet = bag.pets.find((p) => p.id === petId);
  if (!pet || pet.listed) return '无法上架';
  if (price < 1) return '价格无效';
  const def = petDef(pet.defId);
  pet.listed = true;
  pet.listPrice = price;
  bag.tradeSell.push({
    listingId: uid(),
    sellerId: 'self',
    sellerName: bag.displayName,
    defId: pet.defId,
    level: pet.level,
    priceCandy: price,
    wordbookId: pet.wordbookId,
    rarity: def.rarity,
  });
  saveBag(bag);
  return null;
}

/** 购买他人挂单（参考 trade.json sellRatio / rarity 倍率仅作展示） */
export function buyListing(bag: PlayerBag, listingId: string): string | null {
  const idx = bag.tradeSell.findIndex((l) => l.listingId === listingId);
  if (idx < 0) return '挂单不存在';
  const row = bag.tradeSell[idx]!;
  if (row.sellerId === 'self') return '不能买自己的';
  if (bag.candy < row.priceCandy) return '糖果不足';
  if (!canAddPet(bag)) return '背包已满';
  bag.candy -= row.priceCandy;
  bag.pets.push({
    id: uid(),
    defId: row.defId,
    level: row.level,
    wordbookId: row.wordbookId,
    listed: false,
  });
  bag.tradeSell.splice(idx, 1);
  saveBag(bag);
  return null;
}

export function suggestListPrice(def: PetDef, level: number): number {
  return Math.round(18 * level * RARITY_PRICE_MUL[def.rarity]);
}

export function describePet(pet: PetInstance): string {
  const def = petDef(pet.defId);
  const s = statsAtLevel(def, pet.level);
  return `${def.emoji}${def.name} Lv${pet.level} · ATK ${s.atk | 0} ASPD ${s.aspd.toFixed(2)} HP ${s.hp | 0}`;
}

export function addRandomPet(bag: PlayerBag, wordbookId: string, rarity: Rarity = 'common'): PetInstance | null {
  if (!canAddPet(bag)) return null;
  const pool = PET_CATALOG.filter((p) => p.rarity === rarity);
  const def = pool[(Math.random() * pool.length) | 0] ?? PET_CATALOG[0]!;
  const inst: PetInstance = {
    id: uid(),
    defId: def.id,
    level: rarity === 'rare' ? 2 : 1,
    wordbookId,
    listed: false,
  };
  bag.pets.push(inst);
  saveBag(bag);
  return inst;
}
