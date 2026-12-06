import { ASSET, getUrl } from '../assets/loadAssets';
import { EL_CN, upgradeCost, petDef } from '../data/catalog';
import {
  buyListing,
  describePet,
  listForSale,
  ownedPets,
  suggestListPrice,
  tryUpgrade,
  type PetInstance,
  type PlayerBag,
} from '../data/inventoryStore';

export type ScreenId = 'td' | 'codex' | 'trade' | 'learn';

export interface HudHandlers {
  onScreen: (id: ScreenId) => void;
  onPrimaryAction: () => void;
  onSelectPet: (pet: PetInstance) => void;
  onDailyMission: () => void;
  onPractice: () => void;
  onBoostUnlock: () => void;
  onClaimUnlock: (choice: 'pet' | 'candy') => void;
  onRestart: () => void;
}

export class Hud {
  readonly root: HTMLElement;
  private bag: PlayerBag;
  private handlers: HudHandlers;
  private toastEl: HTMLElement;
  private hintEl: HTMLElement;
  private panelEl: HTMLElement;
  private dockEl: HTMLElement;
  private hpEl!: HTMLElement;
  private waveEl!: HTMLElement;

  constructor(host: HTMLElement, bag: PlayerBag, handlers: HudHandlers) {
    this.bag = bag;
    this.handlers = handlers;
    this.root = document.createElement('div');
    this.root.id = 'hud-root';
    host.appendChild(this.root);
    this.root.innerHTML = `
      <div class="topbar">
        <div class="pill hp">🌳 <span data-hp>100</span></div>
        <div class="pill wave">⚔️ <span data-wave>0/5</span></div>
        <div class="pill candy">🍬 <span data-candy>0</span></div>
        <div class="pill shard">✨ <span data-shards>0</span></div>
        <div class="pill api" data-api>mock</div>
        <div class="spacer"></div>
        <button type="button" data-restart>重启</button>
      </div>
      <div class="hint" data-hint></div>
      <div class="panel" data-panel></div>
      <div class="dock" data-dock></div>
      <div class="nav">
        <button type="button" data-nav="td" class="primary">闯关</button>
        <button type="button" data-nav="codex">图鉴</button>
        <button type="button" data-action="primary">开始下一波</button>
        <button type="button" data-nav="learn">去学习</button>
      </div>
      <div class="toast" data-toast></div>
      <div class="modal" data-modal hidden>
        <div class="modal-card">
          <h3>解锁奖励</h3>
          <p data-modal-text></p>
          <div class="row">
            <button type="button" data-unlock="pet">领随机萌宠</button>
            <button type="button" data-unlock="candy">领大额糖果</button>
            <button type="button" data-unlock-dismiss>稍后</button>
          </div>
        </div>
      </div>
    `;
    this.toastEl = this.root.querySelector('[data-toast]')!;
    this.dockEl = this.root.querySelector('[data-dock]')!;
    this.hintEl = this.root.querySelector('[data-hint]')!;
    this.panelEl = this.root.querySelector('[data-panel]')!;
    this.hpEl = this.root.querySelector('[data-hp]')!;
    this.waveEl = this.root.querySelector('[data-wave]')!;

    this.root.querySelectorAll('[data-nav]').forEach((btn) => {
      btn.addEventListener('click', () => {
        const id = (btn as HTMLElement).dataset.nav as ScreenId;
        this.handlers.onScreen(id);
      });
    });
    this.root.querySelector('[data-action="primary"]')!.addEventListener('click', () => {
      this.handlers.onPrimaryAction();
    });
    this.root.querySelector('[data-restart]')!.addEventListener('click', () => this.handlers.onRestart());
    this.root.querySelector('[data-unlock="pet"]')!.addEventListener('click', () => this.handlers.onClaimUnlock('pet'));
    this.root.querySelector('[data-unlock="candy"]')!.addEventListener('click', () => this.handlers.onClaimUnlock('candy'));
    this.root.querySelector('[data-unlock-dismiss]')!.addEventListener('click', () => {
      (this.root.querySelector('[data-modal]') as HTMLElement).hidden = true;
    });
  }

  setApiMode(label: string): void {
    this.root.querySelector('[data-api]')!.textContent = label;
  }

  setModeLabel(label: string): void {
    this.root.querySelector('[data-mode]')!.textContent = label;
  }

  setHint(text: string): void {
    this.hintEl.textContent = text;
  }

  /** Replace topbar emoji with Doubao UI icons when /assets/wg-ui-*.png exists. */
  applyAssetIcons(): void {
    const pills: Array<[string, string, string]> = [
      ['.pill.candy', ASSET.uiCandy, '🍬'],
      ['.pill.shard', ASSET.uiShard, '✨'],
    ];
    for (const [sel, base, emoji] of pills) {
      const el = this.root.querySelector(sel) as HTMLElement | null;
      if (!el || el.dataset.iconApplied) continue;
      const url = getUrl(base);
      if (!url) continue;
      el.dataset.iconApplied = '1';
      const span = el.querySelector('span');
      el.replaceChildren();
      const img = document.createElement('img');
      img.src = url;
      img.width = 18;
      img.height = 18;
      img.alt = emoji;
      img.className = 'hud-icon';
      el.appendChild(img);
      if (span) el.appendChild(span);
    }
  }

  private avatarHtml(defId: string, emoji: string, name: string): string {
    const key = ASSET.pets[defId];
    const url = key ? getUrl(key) : '';
    if (url) {
      return `<img class="pet-avatar" src="${url}" alt="${name}" width="36" height="36" />`;
    }
    return `<span class="pet-emoji">${emoji}</span>`;
  }

  syncBag(bag: PlayerBag): void {
    this.bag = bag;
    this.root.querySelector('[data-candy]')!.textContent = String(bag.candy);
    this.root.querySelector('[data-shards]')!.textContent = String(bag.shards);
  }

  toast(msg: string): void {
    this.toastEl.textContent = msg;
    this.toastEl.classList.add('show');
    window.setTimeout(() => this.toastEl.classList.remove('show'), 1400);
  }

  showUnlock(text: string): void {
    const modal = this.root.querySelector('[data-modal]') as HTMLElement;
    this.root.querySelector('[data-modal-text]')!.textContent = text;
    modal.hidden = false;
  }

  hideUnlock(): void {
    (this.root.querySelector('[data-modal]') as HTMLElement).hidden = true;
  }

  renderCodex(): void {
    const pets = ownedPets(this.bag);
    this.panelEl.innerHTML = `<h2>图鉴 / 养成</h2><p class="muted">升级只耗糖果。容量与成长表参考 lost-storm。</p>`;
    for (const pet of pets) {
      const def = petDef(pet.defId);
      const cost = upgradeCost(pet.level);
      const row = document.createElement('div');
      row.className = 'card';
      row.innerHTML = `<div class="card-face">${this.avatarHtml(def.id, def.emoji, def.name)}<div>${describePet(pet)} · ${EL_CN[def.element]} · ${pet.wordbookId}</div></div>`;
      const up = document.createElement('button');
      up.type = 'button';
      up.textContent = `升级 ${cost}🍬`;
      up.onclick = () => {
        const err = tryUpgrade(this.bag, pet.id);
        if (err) this.toast(err);
        else {
          this.toast('升级成功');
          this.syncBag(this.bag);
          this.renderCodex();
        }
      };
      const sel = document.createElement('button');
      sel.type = 'button';
      sel.textContent = '选出战';
      sel.onclick = () => {
        this.handlers.onSelectPet(pet);
        this.toast(`已选出战 ${def.name}`);
      };
      row.append(up, sel);
      this.panelEl.appendChild(row);
    }
  }

  renderTrade(): void {
    this.panelEl.innerHTML = `<h2>交易（仅糖果）</h2><p class="muted">挂单参考 lost-storm trade.json。</p>`;
    for (const listing of this.bag.tradeSell) {
      const def = petDef(listing.defId);
      const row = document.createElement('div');
      row.className = 'card';
      row.innerHTML = `<div>${def.emoji}${def.name} Lv${listing.level} · ${listing.priceCandy}🍬 · ${listing.sellerName}</div>`;
      if (listing.sellerId !== 'self') {
        const buy = document.createElement('button');
        buy.type = 'button';
        buy.textContent = '购买';
        buy.onclick = () => {
          const err = buyListing(this.bag, listing.listingId);
          if (err) this.toast(err);
          else {
            this.toast('购买成功');
            this.syncBag(this.bag);
            this.renderTrade();
          }
        };
        row.appendChild(buy);
      }
      this.panelEl.appendChild(row);
    }
    this.panelEl.insertAdjacentHTML('beforeend', '<h3>出售我的宠</h3>');
    for (const pet of ownedPets(this.bag)) {
      const def = petDef(pet.defId);
      const price = suggestListPrice(def, pet.level);
      const row = document.createElement('div');
      row.className = 'card';
      row.innerHTML = `<div>${describePet(pet)}</div>`;
      const sell = document.createElement('button');
      sell.type = 'button';
      sell.textContent = `挂单 ${price}🍬`;
      sell.onclick = () => {
        const err = listForSale(this.bag, pet.id, price);
        if (err) this.toast(err);
        else {
          this.toast('已挂单');
          this.syncBag(this.bag);
          this.renderTrade();
        }
      };
      row.appendChild(sell);
      this.panelEl.appendChild(row);
    }
  }

  renderLearn(): void {
    this.panelEl.innerHTML = `
      <h2>前往学习</h2>
      <p class="muted">学习进度决定出战萌宠与解锁奖励；塔防本身不消耗任何货币。</p>
      <button type="button" data-daily>模拟：今日日课完成 +1 弹珠</button>
      <button type="button" data-practice>模拟单项练习 +1</button>
      <button type="button" data-boost>Mock：满足解锁条件</button>
    `;
    this.panelEl.querySelector('[data-daily]')!.addEventListener('click', () => this.handlers.onDailyMission());
    this.panelEl.querySelector('[data-practice]')!.addEventListener('click', () => this.handlers.onPractice());
    this.panelEl.querySelector('[data-boost]')!.addEventListener('click', () => this.handlers.onBoostUnlock());
  }

  syncBattle(s: { wave: number; maxWaves: number; baseHp: number; baseMax: number }): void {
    this.hpEl.textContent = String(Math.max(0, Math.round(s.baseHp)));
    this.waveEl.textContent = `${s.wave}/${s.maxWaves}`;
  }

  setPrimaryLabel(label: string): void {
    const btn = this.root.querySelector('[data-action="primary"]') as HTMLElement | null;
    if (btn) btn.textContent = label;
  }

  /** 出战码头：萌宠横排，点一下选中，再点塔位放置。 */
  renderDock(pets: PetInstance[], selectedId: string | null): void {
    this.dockEl.replaceChildren();
    for (const pet of pets) {
      const def = petDef(pet.defId);
      const key = ASSET.pets[def.id];
      const url = key ? getUrl(key) : '';
      const chip = document.createElement('button');
      chip.type = 'button';
      chip.className = `dock-chip${pet.id === selectedId ? ' on' : ''}`;
      chip.innerHTML = `
        ${url ? `<img src="${url}" alt="${def.name}" />` : `<span class="pet-emoji">${def.emoji}</span>`}
        <span class="dock-meta"><em>${def.name}</em><b>Lv${pet.level}</b></span>
        <i class="el ${def.element}">${EL_CN[def.element]}</i>`;
      chip.addEventListener('click', () => this.handlers.onSelectPet(pet));
      this.dockEl.appendChild(chip);
    }
    this.dockEl.hidden = this.dockEl.childElementCount === 0;
  }

  showPanel(kind: ScreenId | 'none'): void {
    this.panelEl.style.display = kind === 'td' || kind === 'none' ? 'none' : 'block';
    if (kind === 'codex') this.renderCodex();
    if (kind === 'trade') this.renderTrade();
    if (kind === 'learn') this.renderLearn();
  }
}
