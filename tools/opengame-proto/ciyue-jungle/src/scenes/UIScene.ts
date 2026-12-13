import Phaser from 'phaser';

/**
 * Minimal HUD shell for 词跃 — gameplay HUD lives in CiyueLevelScene.
 * Keeps OpenGame scene graph (level launches UIScene).
 */
export default class UIScene extends Phaser.Scene {
  public currentGameSceneKey: string | null = null;

  constructor() {
    super({ key: 'UIScene' });
  }

  init(data: { gameSceneKey?: string }): void {
    this.currentGameSceneKey = data.gameSceneKey || null;
  }

  create(): void {
    // Intentionally empty: CiyueLevelScene draws its own HUD + pads.
  }
}
