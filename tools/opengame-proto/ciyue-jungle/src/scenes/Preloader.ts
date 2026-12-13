import Phaser from 'phaser';
import { ensureCiyueTextures } from '../ciyue/textures';

/**
 * Preloader — OpenGame template structure, procedural textures for 词跃.
 */
export class Preloader extends Phaser.Scene {
  constructor() {
    super('Preloader');
  }

  preload(): void {
    // OpenGame Preloader normally loads asset-pack.json; 词跃 is procedural.
  }

  create(): void {
    ensureCiyueTextures(this);
    this.scene.start('TitleScreen');
  }
}
