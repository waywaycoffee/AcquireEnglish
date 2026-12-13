/**
 * 词跃丛林 player — OpenGame BasePlayer + PlatformerMovement.
 * Combat keys exist on the base class but are unused in this word-jump mode.
 */
import Phaser from 'phaser';
import { BasePlayer, type PlayerConfig } from './BasePlayer';
import gameConfig from '../gameConfig.json';

const playerConfig = gameConfig.playerConfig ?? {
  maxHealth: { value: 3 },
  walkSpeed: { value: 160 },
  jumpPower: { value: 520 },
  attackDamage: { value: 0 },
  hurtingDuration: { value: 200 },
  invulnerableTime: { value: 900 },
  gravityY: { value: 1100 },
};

export class CiyuePlayer extends BasePlayer {
  /** Soft input from on-screen pads / tap-to-jump (-1|0|1). */
  public touchMove: -1 | 0 | 1 = 0;

  constructor(scene: Phaser.Scene, x: number, y: number) {
    const config: PlayerConfig = {
      textureKey: 'ciyue_player',
      displayHeight: 72,
      bodyWidthFactor: 0.55,
      bodyHeightFactor: 0.8,
      verticalVisualOffset: 0,
      stats: {
        maxHealth: playerConfig.maxHealth.value,
        walkSpeed: playerConfig.walkSpeed.value,
        jumpPower: playerConfig.jumpPower.value,
        attackDamage: playerConfig.attackDamage.value,
        hurtingDuration: playerConfig.hurtingDuration.value,
        invulnerableTime: playerConfig.invulnerableTime.value,
        gravityY: playerConfig.gravityY.value,
      },
      movement: {
        airControl: 0.9,
        coyoteTime: 120,
        jumpBufferTime: 100,
        doubleJumpEnabled: false,
      },
      animKeys: {
        idle: 'player_idle_anim',
        walk: 'player_walk_anim',
        jumpUp: 'player_jump_up_anim',
        jumpDown: 'player_jump_down_anim',
        punch: 'player_punch_anim',
        kick: 'player_kick_anim',
        shoot: 'player_shoot_anim',
        ultimate: 'player_ultimate_anim',
        die: 'player_die_anim',
      },
    };
    super(scene, x, y, config);
  }

  /** Merge touch pads into keyboard-driven FSM before base update. */
  override update(
    wasdKeys: {
      W: Phaser.Input.Keyboard.Key;
      A: Phaser.Input.Keyboard.Key;
      S: Phaser.Input.Keyboard.Key;
      D: Phaser.Input.Keyboard.Key;
    },
    spaceKey: Phaser.Input.Keyboard.Key,
    shiftKey: Phaser.Input.Keyboard.Key,
    eKey: Phaser.Input.Keyboard.Key,
    qKey: Phaser.Input.Keyboard.Key,
  ): void {
    // Phaser Key.isDown is writable; mirror hold pads for PlayerFSM.
    if (this.touchMove < 0) {
      wasdKeys.A.isDown = true;
      wasdKeys.D.isDown = false;
    } else if (this.touchMove > 0) {
      wasdKeys.D.isDown = true;
      wasdKeys.A.isDown = false;
    }

    super.update(wasdKeys, spaceKey, shiftKey, eKey, qKey);
  }

  /** Nudge toward a world X (tap-a-platform assist). */
  steerToward(worldX: number): void {
    const dx = worldX - this.x;
    if (Math.abs(dx) < 12) {
      this.touchMove = 0;
      return;
    }
    this.touchMove = dx < 0 ? -1 : 1;
  }

  /** Use OpenGame PlatformerMovement.jump() directly for pads / taps. */
  queueJump(): void {
    this.movement.jump();
  }
}
