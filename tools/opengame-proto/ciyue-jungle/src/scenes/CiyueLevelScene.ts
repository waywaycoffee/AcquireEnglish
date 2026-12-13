/**
 * 词跃丛林 level — OpenGame BaseLevelScene + PlatformerMovement collisions.
 * Word platforms are procedural StaticBodies (no Tiled required for v1).
 */
import Phaser from 'phaser';
import { BaseLevelScene } from './BaseLevelScene';
import { CiyuePlayer } from '../characters/CiyuePlayer';
import { ensureCiyueTextures } from '../ciyue/textures';
import {
  layoutChoices,
  pickRound,
  type WordRound,
} from '../ciyue/wordBank';

type WordPlatform = Phaser.Physics.Arcade.Image & {
  word?: string;
  isCorrect?: boolean;
  label?: Phaser.GameObjects.Text;
  resolved?: boolean;
};

export class CiyueLevelScene extends BaseLevelScene {
  public platforms!: Phaser.Physics.Arcade.StaticGroup;
  public stage = 1;
  public candy = 0;
  public score = 0;
  public hintCost = 3;
  public currentRound: WordRound | null = null;
  public usedWords = new Set<string>();
  public wordPlatforms: WordPlatform[] = [];
  public basePlatform!: Phaser.Physics.Arcade.Image;
  public hud!: {
    stageText: Phaser.GameObjects.Text;
    glossText: Phaser.GameObjects.Text;
    heartsText: Phaser.GameObjects.Text;
    candyText: Phaser.GameObjects.Text;
    banner: Phaser.GameObjects.Text;
  };
  public padLeft = false;
  public padRight = false;
  private settlingWrong = false;
  public runOver = false;

  constructor() {
    super({ key: 'CiyueLevelScene' });
  }

  preload(): void {
    ensureCiyueTextures(this);
  }

  create(): void {
    this.createBaseElements();
    this.cameras.main.fadeIn(400);
    this.spawnWordStage(false);
    this.buildHud();
    this.buildTouchPads();
  }

  update(): void {
    if (this.runOver) {
      window.AcquireKupao?.tick();
      return;
    }
    const player = this.player as CiyuePlayer;
    if (player && !player.isDead) {
      player.touchMove = this.padLeft ? -1 : this.padRight ? 1 : player.touchMove;
      if (!this.padLeft && !this.padRight && Math.abs(player.body?.velocity.x ?? 0) < 20) {
        // keep steerToward sticky until near target; cleared in checkLanding
      }
    }
    this.baseUpdate();
    this.refreshHud();
    this.checkWordLandings();
    this.checkFallOut();
    window.AcquireKupao?.tick();
  }

  setupMapSize(): void {
    this.tileSize = 64;
    this.mapWidth = 430;
    this.mapHeight = 3200;
  }

  createBackground(): void {
    this.background = this.add.tileSprite(
      0,
      0,
      this.mapWidth,
      this.mapHeight,
      'ciyue_bg',
    );
    this.background.setOrigin(0, 0);
    this.background.setScrollFactor(0.15, 0.4);
    this.background.setDepth(-100);
  }

  createTileMap(): void {
    // Satisfy BaseLevelScene tilemap contract with a blank layer.
    this.map = this.make.tilemap({
      tileWidth: 64,
      tileHeight: 64,
      width: 8,
      height: 50,
    });
    this.groundTileset = this.map.addTilesetImage('empty', '__empty_tile')!;
    this.groundLayer = this.map.createBlankLayer(
      'Ground',
      this.groundTileset,
      0,
      0,
    )!;
    this.groundLayer.setCollisionByExclusion([-1]);
    this.groundLayer.setVisible(false);

    this.platforms = this.physics.add.staticGroup();
    const baseY = this.mapHeight - 120;
    this.basePlatform = this.platforms.create(
      this.mapWidth / 2,
      baseY,
      'ciyue_base',
    ) as Phaser.Physics.Arcade.Image;
    this.basePlatform.setOrigin(0.5, 0.5);
    this.basePlatform.refreshBody();
  }

  createDecorations(): void {
    // fireflies
    for (let i = 0; i < 18; i++) {
      const x = Phaser.Math.Between(20, this.mapWidth - 20);
      const y = Phaser.Math.Between(40, this.mapHeight - 200);
      const dot = this.add.circle(x, y, 2, 0xfff59d, 0.7);
      dot.setDepth(-50);
      this.tweens.add({
        targets: dot,
        alpha: { from: 0.2, to: 0.9 },
        y: y + Phaser.Math.Between(-18, 18),
        duration: Phaser.Math.Between(1400, 2800),
        yoyo: true,
        repeat: -1,
      });
    }
  }

  createPlayer(): void {
    const spawnX = this.mapWidth / 2;
    const spawnY = this.mapHeight - 180;
    this.player = new CiyuePlayer(this, spawnX, spawnY);
  }

  createEnemies(): void {
    // Word-jump mode: no enemies.
  }

  /** Use StaticGroup platforms instead of empty tile layer. */
  override setupBaseCollisions(): void {
    this.physics.add.collider(this.player, this.platforms);
  }

  /** Word stages own the win path — empty enemy group must not auto-clear. */
  override checkWinCondition(): void {
    // no-op
  }

  protected override onPlayerDeath(): void {
    this.runOver = true;
    this.backgroundMusic?.stop();
    super.onPlayerDeath();
  }

  protected override onLevelComplete(): void {
    this.runOver = true;
    this.backgroundMusic?.stop();
    super.onLevelComplete();
  }

  // ---- 词跃 gameplay -------------------------------------------------

  spawnWordStage(advanceCamera: boolean): void {
    this.clearWordPlatforms();
    this.settlingWrong = false;
    this.currentRound = pickRound(this.usedWords);
    this.usedWords.add(this.currentRound.correct);
    const choices = layoutChoices(this.currentRound);

    const playerY = this.player?.y ?? this.mapHeight - 180;
    const rowY = Math.min(playerY - 220, this.mapHeight - 120 - this.stage * 200);
    const xs = [this.mapWidth * 0.2, this.mapWidth * 0.5, this.mapWidth * 0.8];

    this.wordPlatforms = [];
    choices.forEach((word, i) => {
      const isCorrect = word === this.currentRound!.correct;
      const tex = isCorrect ? 'ciyue_platform_glow' : 'ciyue_platform';
      const plat = this.platforms.create(xs[i], rowY, tex) as WordPlatform;
      plat.setOrigin(0.5, 0.5);
      plat.refreshBody();
      plat.word = word;
      plat.isCorrect = isCorrect;
      plat.resolved = false;
      plat.setInteractive({ useHandCursor: true });
      plat.on('pointerdown', () => this.onTapPlatform(plat));

      const label = this.add
        .text(xs[i], rowY - 28, word, {
          fontFamily: 'PingFang SC, Noto Sans SC, sans-serif',
          fontSize: '20px',
          color: '#f5efe3',
          stroke: '#2a1a0a',
          strokeThickness: 4,
          fontStyle: 'bold',
        })
        .setOrigin(0.5);
      label.setDepth(20);
      plat.label = label;
      this.wordPlatforms.push(plat);
    });

    if (advanceCamera && this.player) {
      this.cameras.main.pan(
        this.mapWidth / 2,
        Math.max(rowY - 80, this.player.y - 120),
        450,
        'Sine.easeInOut',
      );
    }
  }

  clearWordPlatforms(): void {
    for (const p of this.wordPlatforms) {
      p.label?.destroy();
      p.destroy();
    }
    this.wordPlatforms = [];
  }

  onTapPlatform(plat: WordPlatform): void {
    if (this.runOver || this.settlingWrong || !this.player) return;
    const p = this.player as CiyuePlayer;
    p.steerToward(plat.x);
    p.queueJump();
  }

  checkWordLandings(): void {
    if (!this.player || this.player.isDead || this.settlingWrong) return;
    const body = this.player.body as Phaser.Physics.Arcade.Body;
    if (!body.onFloor()) return;

    for (const plat of this.wordPlatforms) {
      if (plat.resolved || !plat.active) continue;
      const bounds = plat.getBounds();
      const px = this.player.x;
      const py = this.player.y;
      const onTop =
        px > bounds.left + 8 &&
        px < bounds.right - 8 &&
        py < bounds.top + 28 &&
        py > bounds.top - 40;
      if (!onTop) continue;

      plat.resolved = true;
      if (plat.isCorrect) {
        this.onCorrectLanding(plat);
      } else {
        this.onWrongLanding(plat);
      }
      break;
    }
  }

  onCorrectLanding(plat: WordPlatform): void {
    this.candy += 1;
    this.score += 10;
    this.stage += 1;
    (this.player as CiyuePlayer).touchMove = 0;

    this.add
      .text(plat.x, plat.y - 50, '+1 🍬', {
        fontSize: '22px',
        color: '#ffe082',
        stroke: '#000',
        strokeThickness: 3,
      })
      .setOrigin(0.5)
      .setDepth(50);

    this.cameras.main.flash(120, 120, 220, 140);

    if (this.stage > 12) {
      this.gameCompleted = true;
      this.onLevelComplete();
      return;
    }

    this.time.delayedCall(350, () => {
      // Keep the correct platform as a new resting ledge; clear others.
      for (const p of this.wordPlatforms) {
        if (p === plat) continue;
        p.label?.destroy();
        p.destroy();
      }
      this.wordPlatforms = this.wordPlatforms.filter((p) => p === plat);
      plat.label?.setColor('#b9f6ca');
      this.spawnWordStage(true);
    });
  }

  onWrongLanding(plat: WordPlatform): void {
    this.settlingWrong = true;
    (this.player as CiyuePlayer).touchMove = 0;
    this.player.takeDamage(1);
    this.showDamageNumber(this.player.x, this.player.y - 20, 1, '#ff6666');
    this.cameras.main.shake(160, 0.01);

    plat.setTint(0xff6666);
    this.time.delayedCall(400, () => {
      if (this.player?.isDead) {
        this.runOver = true;
        return;
      }
      // Bounce player back toward base / last safe Y
      this.player.setVelocity(-120, -280);
      this.settlingWrong = false;
      plat.resolved = false;
      plat.clearTint();
    });
  }

  checkFallOut(): void {
    if (!this.player || this.player.isDead || this.runOver) return;
    if (this.player.y > this.mapHeight + 40) {
      this.player.health = 0;
      this.player.isDead = true;
      this.onPlayerDeath();
    }
  }

  buildHud(): void {
    const fixed = (obj: Phaser.GameObjects.GameObject) => {
      (obj as any).setScrollFactor?.(0);
      (obj as any).setDepth?.(200);
    };

    const title = this.add
      .text(16, 18, '词跃丛林', {
        fontFamily: 'PingFang SC, sans-serif',
        fontSize: '18px',
        color: '#2a1a0a',
        backgroundColor: '#e8d7b8',
        padding: { x: 12, y: 6 },
      })
      .setOrigin(0, 0);
    fixed(title);

    const stageText = this.add
      .text(this.mapWidth / 2, 22, '第 1 段', {
        fontFamily: 'PingFang SC, sans-serif',
        fontSize: '16px',
        color: '#2a1a0a',
        backgroundColor: '#e8d7b8',
        padding: { x: 14, y: 6 },
      })
      .setOrigin(0.5, 0);
    fixed(stageText);

    const heartsText = this.add
      .text(16, 56, '❤❤❤  3/3', {
        fontFamily: 'PingFang SC, sans-serif',
        fontSize: '16px',
        color: '#ff8a80',
      })
      .setOrigin(0, 0);
    fixed(heartsText);

    const candyText = this.add
      .text(this.mapWidth - 16, 56, '🍬 0', {
        fontFamily: 'PingFang SC, sans-serif',
        fontSize: '16px',
        color: '#ffe082',
      })
      .setOrigin(1, 0);
    fixed(candyText);

    const banner = this.add
      .text(this.mapWidth / 2, this.scale.height - 150, '踩对词跳上去', {
        fontFamily: 'PingFang SC, sans-serif',
        fontSize: '18px',
        color: '#2a1a0a',
        backgroundColor: '#e8d7b8',
        padding: { x: 18, y: 10 },
      })
      .setOrigin(0.5)
      .setScrollFactor(0)
      .setDepth(200);

    const glossText = this.add
      .text(this.mapWidth / 2, this.scale.height - 96, '', {
        fontFamily: 'PingFang SC, sans-serif',
        fontSize: '20px',
        color: '#e8f5e9',
        backgroundColor: '#1b3d2f',
        padding: { x: 16, y: 10 },
      })
      .setOrigin(0.5)
      .setScrollFactor(0)
      .setDepth(200);

    this.hud = { stageText, glossText, heartsText, candyText, banner };
  }

  refreshHud(): void {
    if (!this.hud) return;
    const hp = Math.max(0, this.player?.health ?? 0);
    const max = this.player?.maxHealth ?? 3;
    const hearts = '❤'.repeat(hp) + '♡'.repeat(Math.max(0, max - hp));
    this.hud.heartsText.setText(`${hearts}  ${hp}/${max}`);
    this.hud.candyText.setText(`🍬 ${this.candy}`);
    this.hud.stageText.setText(`第 ${this.stage} 段`);
    const gloss = this.currentRound?.gloss ?? '';
    this.hud.glossText.setText(`🌿 中文 gloss 提示  ${gloss}`);
  }

  buildTouchPads(): void {
    const y = this.scale.height - 36;
    const mk = (x: number, label: string, on: () => void, off: () => void) => {
      const btn = this.add
        .text(x, y, label, {
          fontSize: '28px',
          color: '#fff',
          backgroundColor: '#00000088',
          padding: { x: 18, y: 10 },
        })
        .setOrigin(0.5)
        .setScrollFactor(0)
        .setDepth(210)
        .setInteractive({ useHandCursor: true });
      btn.on('pointerdown', on);
      btn.on('pointerup', off);
      btn.on('pointerout', off);
    };
    mk(
      56,
      '◀',
      () => {
        this.padLeft = true;
      },
      () => {
        this.padLeft = false;
        (this.player as CiyuePlayer).touchMove = 0;
      },
    );
    mk(
      this.mapWidth - 56,
      '▶',
      () => {
        this.padRight = true;
      },
      () => {
        this.padRight = false;
        (this.player as CiyuePlayer).touchMove = 0;
      },
    );
    mk(
      this.mapWidth / 2,
      '⬆ 跳',
      () => {
        (this.player as CiyuePlayer)?.queueJump();
      },
      () => {},
    );

    // Hint button (costs candy)
    const hint = this.add
      .text(this.mapWidth - 20, this.scale.height - 96, '提示 ·3🍬', {
        fontSize: '14px',
        color: '#1b3d2f',
        backgroundColor: '#8bc34a',
        padding: { x: 12, y: 8 },
      })
      .setOrigin(1, 0.5)
      .setScrollFactor(0)
      .setDepth(210)
      .setInteractive({ useHandCursor: true });
    hint.on('pointerdown', () => this.useHint());
  }

  useHint(): void {
    if (this.candy < this.hintCost || !this.currentRound) return;
    this.candy -= this.hintCost;
    for (const p of this.wordPlatforms) {
      if (p.isCorrect) {
        p.setTint(0xb9f6ca);
        p.label?.setColor('#b9f6ca');
      } else {
        p.setAlpha(0.45);
      }
    }
  }
}
