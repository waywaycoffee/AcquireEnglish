import Phaser from 'phaser';

/** Procedural textures so the OpenGame scaffold runs without AI asset packs. */
export function ensureCiyueTextures(scene: Phaser.Scene): void {
  const g = scene.make.graphics({ x: 0, y: 0 }, false);

  if (!scene.textures.exists('ciyue_player')) {
    g.clear();
    // body
    g.fillStyle(0xe8c48a, 1);
    g.fillCircle(48, 56, 36);
    // belly
    g.fillStyle(0xfff3d9, 1);
    g.fillCircle(48, 64, 22);
    // hat
    g.fillStyle(0x4caf6a, 1);
    g.fillEllipse(48, 28, 44, 22);
    g.fillStyle(0x6bcf84, 1);
    g.fillCircle(48, 18, 10);
    // eyes
    g.fillStyle(0x2a2a2a, 1);
    g.fillCircle(36, 52, 4);
    g.fillCircle(60, 52, 4);
    g.generateTexture('ciyue_player', 96, 96);
  }

  if (!scene.textures.exists('ciyue_platform')) {
    g.clear();
    g.fillStyle(0x6b4423, 1);
    g.fillRoundedRect(0, 16, 160, 36, 10);
    g.fillStyle(0x4a7c59, 1);
    g.fillRoundedRect(4, 8, 152, 18, 8);
    g.fillStyle(0x8bc34a, 0.85);
    g.fillEllipse(80, 14, 120, 16);
    g.generateTexture('ciyue_platform', 160, 56);
  }

  if (!scene.textures.exists('ciyue_platform_glow')) {
    g.clear();
    g.fillStyle(0x7cff9a, 0.35);
    g.fillRoundedRect(0, 0, 176, 72, 16);
    g.fillStyle(0x6b4423, 1);
    g.fillRoundedRect(8, 24, 160, 36, 10);
    g.fillStyle(0x4a7c59, 1);
    g.fillRoundedRect(12, 16, 152, 18, 8);
    g.generateTexture('ciyue_platform_glow', 176, 72);
  }

  if (!scene.textures.exists('ciyue_base')) {
    g.clear();
    g.fillStyle(0x5a3a1e, 1);
    g.fillRoundedRect(0, 20, 220, 44, 12);
    g.fillStyle(0x3d6b4f, 1);
    g.fillRoundedRect(6, 8, 208, 28, 10);
    g.generateTexture('ciyue_base', 220, 72);
  }

  if (!scene.textures.exists('ciyue_bg')) {
    g.clear();
    // night forest gradient blocks
    g.fillStyle(0x0e1d18, 1);
    g.fillRect(0, 0, 64, 64);
    g.fillStyle(0x163528, 1);
    g.fillRect(0, 40, 64, 24);
    g.fillStyle(0x1f4a36, 0.5);
    g.fillTriangle(8, 64, 24, 20, 40, 64);
    g.fillTriangle(28, 64, 48, 12, 68, 64);
    g.generateTexture('ciyue_bg', 64, 64);
  }

  if (!scene.textures.exists('__empty_tile')) {
    g.clear();
    g.fillStyle(0x000000, 0);
    g.fillRect(0, 0, 64, 64);
    g.generateTexture('__empty_tile', 64, 64);
  }

  g.destroy();

  const animKeys = [
    'player_idle_anim',
    'player_walk_anim',
    'player_jump_up_anim',
    'player_jump_down_anim',
    'player_punch_anim',
    'player_kick_anim',
    'player_shoot_anim',
    'player_ultimate_anim',
    'player_die_anim',
  ];
  for (const key of animKeys) {
    if (!scene.anims.exists(key)) {
      scene.anims.create({
        key,
        frames: [{ key: 'ciyue_player' }],
        frameRate: 1,
        repeat: -1,
      });
    }
  }
}
