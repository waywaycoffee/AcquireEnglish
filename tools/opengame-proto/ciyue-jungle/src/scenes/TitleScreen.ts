import Phaser from 'phaser';
import { LevelManager } from '../LevelManager';
import * as utils from '../utils';
import { ensureCiyueTextures } from '../ciyue/textures';

/**
 * Title Screen Scene - Game start screen
 * This file is a STANDARD TEMPLATE
 *
 * TODO for AI: Customize the following:
 * 1. createDOMUI() - Modify the HTML/CSS to match game theme
 * 2. initializeSounds() - Change background music key to your game's music
 * 3. startGame() - Change UI click sound key if needed
 */
export class TitleScreen extends Phaser.Scene {
  // UI elements
  public uiContainer!: Phaser.GameObjects.DOMElement;

  // Input controls - HTML event handlers
  public keydownHandler?: (event: KeyboardEvent) => void;
  public clickHandler?: (event: Event) => void;

  // Audio
  public backgroundMusic!: Phaser.Sound.BaseSound;

  // State flags
  public isStarting: boolean = false;

  constructor() {
    super({
      key: 'TitleScreen',
    });
    this.isStarting = false;
  }

  init(): void {
    // Reset start flag
    this.isStarting = false;
  }

  create(): void {
    ensureCiyueTextures(this);
    this.initializeSounds();
    this.createBackground();
    this.createDOMUI();
    this.setupInputs();
    this.playBackgroundMusic();
    this.events.once('shutdown', () => {
      this.cleanupEventListeners();
    });
  }

  /**
   * Create the title screen background using a Phaser image.
   * Shows the background art with a semi-transparent dark overlay for text contrast.
   * Falls back to a solid dark color if the texture is not available.
   * TODO: Change 'title_bg' to your actual background asset key.
   */
  createBackground(): void {
    const cam = this.cameras.main;
    const bg = this.add.tileSprite(
      cam.width / 2,
      cam.height / 2,
      cam.width,
      cam.height,
      'ciyue_bg',
    );
    bg.setDepth(0);
    this.add
      .rectangle(cam.width / 2, cam.height / 2, cam.width, cam.height, 0x0e1d18, 0.35)
      .setDepth(1);
    if (this.textures.exists('ciyue_player')) {
      this.add
        .image(cam.width / 2, cam.height * 0.42, 'ciyue_player')
        .setDisplaySize(140, 140)
        .setDepth(2);
    }
  }

  /**
   * TODO: Customize this method to match your game's visual theme
   * - Change background image/color
   * - Change game title image or text
   * - Modify animations and styles
   */
  createDOMUI(): void {
    const uiHTML = `
      <div id="title-screen-container" class="fixed top-0 left-0 w-full h-full pointer-events-none z-[1000] flex flex-col justify-between items-center" style="background-color: transparent; font-family: 'PingFang SC', 'Noto Sans SC', sans-serif;">
        <div class="flex flex-col items-center justify-between pt-16 pb-24 w-full text-center pointer-events-auto h-full relative z-10">
          <div class="flex-shrink-0 flex flex-col items-center gap-2">
            <div class="text-[#2a1a0a] text-4xl font-bold px-5 py-2 rounded-2xl" style="background:#e8d7b8;">
              词跃丛林
            </div>
            <div class="text-[#c8e6c9] text-sm mt-2">踩对词，跳上去</div>
          </div>
          <div class="flex-grow"></div>
          <div class="text-[#ffe082] font-bold flex-shrink-0" style="
            font-size: 22px;
            text-shadow: 2px 2px 0 #000;
            animation: titleBlink 1s ease-in-out infinite alternate;
          ">轻触开始</div>
        </div>
        <style>
          @keyframes titleBlink {
            from { opacity: 0.35; }
            to { opacity: 1; }
          }
        </style>
      </div>
    `;
    this.uiContainer = utils.initUIDom(this, uiHTML);
  }

  /**
   * Standard input setup - DO NOT MODIFY
   */
  setupInputs(): void {
    // Add HTML event listeners for keyboard and mouse events
    const handleStart = (event: Event) => {
      event.preventDefault();
      this.startGame();
    };

    // Listen for Enter and Space key events on the document
    const handleKeyDown = (event: KeyboardEvent) => {
      if (event.code === 'Enter' || event.code === 'Space') {
        event.preventDefault();
        this.startGame();
      }
    };

    // Add event listeners
    document.addEventListener('keydown', handleKeyDown);

    // Add click event to the UI container
    if (this.uiContainer && this.uiContainer.node) {
      this.uiContainer.node.addEventListener('click', handleStart);
    }

    // Store event listeners for cleanup
    this.keydownHandler = handleKeyDown;
    this.clickHandler = handleStart;
  }

  /**
   * TODO: Change the music key to your game's title screen music
   */
  initializeSounds(): void {
    // TODO: Replace "title_screen_music" with your actual music asset key
    // this.backgroundMusic = this.sound.add("title_screen_music", {
    //   volume: 0.4,
    //   loop: true,
    // });
  }

  playBackgroundMusic(): void {
    // Play the initialized background music
    if (this.backgroundMusic) {
      this.backgroundMusic.play();
    }
  }

  /**
   * Standard game start logic - DO NOT MODIFY structure
   * TODO: Change "ui_click" to your actual UI click sound key
   */
  startGame(): void {
    // Prevent multiple triggers
    if (this.isStarting) return;
    this.isStarting = true;

    // Play click sound
    // TODO: Replace "ui_click" with your actual sound asset key
    // this.sound.play("ui_click", { volume: 0.3 });

    // Clean up event listeners
    this.cleanupEventListeners();

    // Stop background music
    if (this.backgroundMusic) {
      this.backgroundMusic.stop();
    }

    // Add transition effect
    this.cameras.main.fadeOut(500, 0, 0, 0);

    // Start first level after delay
    this.time.delayedCall(500, () => {
      const firstLevelScene = LevelManager.getFirstLevelScene();
      if (firstLevelScene) {
        this.scene.start(firstLevelScene);
      } else {
        console.error('No first level scene found in LEVEL_ORDER');
      }
    });
  }

  /**
   * Standard cleanup - DO NOT MODIFY
   */
  cleanupEventListeners(): void {
    // Remove HTML event listeners
    if (this.keydownHandler) {
      document.removeEventListener('keydown', this.keydownHandler);
    }

    if (this.clickHandler && this.uiContainer && this.uiContainer.node) {
      this.uiContainer.node.removeEventListener('click', this.clickHandler);
    }
  }

  update(): void {
    // Title screen doesn't need special update logic
  }
}
