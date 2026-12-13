import Phaser from 'phaser';
import { screenSize, debugConfig, renderConfig } from './gameConfig.json';
import './styles/tailwind.css';

import { Preloader } from './scenes/Preloader';
import { TitleScreen } from './scenes/TitleScreen';
import UIScene from './scenes/UIScene';
import { PauseUIScene } from './scenes/PauseUIScene';
import { VictoryUIScene } from './scenes/VictoryUIScene';
import { GameCompleteUIScene } from './scenes/GameCompleteUIScene';
import { GameOverUIScene } from './scenes/GameOverUIScene';
import { CiyueLevelScene } from './scenes/CiyueLevelScene';
import { installFlutterBridge } from './ciyue/flutterBridge';

const config: Phaser.Types.Core.GameConfig = {
  type: Phaser.AUTO,
  width: screenSize.width.value,
  height: screenSize.height.value,
  backgroundColor: '#0e1d18',
  parent: 'game-container',
  dom: {
    createContainer: true,
  },
  scale: {
    mode: Phaser.Scale.FIT,
    autoCenter: Phaser.Scale.CENTER_BOTH,
  },
  physics: {
    default: 'arcade',
    arcade: {
      fps: 120,
      gravity: { x: 0, y: 0 },
      debug: debugConfig.debug.value,
    },
  },
  pixelArt: renderConfig.pixelArt.value,
  input: {
    activePointers: 3,
  },
};

const game = new Phaser.Game(config);
(window as any).__ciyueGame = game;

game.scene.add('Preloader', Preloader, true);
game.scene.add('TitleScreen', TitleScreen);
game.scene.add('CiyueLevelScene', CiyueLevelScene);
game.scene.add('UIScene', UIScene);
game.scene.add('PauseUIScene', PauseUIScene);
game.scene.add('VictoryUIScene', VictoryUIScene);
game.scene.add('GameCompleteUIScene', GameCompleteUIScene);
game.scene.add('GameOverUIScene', GameOverUIScene);

installFlutterBridge(() => {
  const level = game.scene.getScene('CiyueLevelScene') as CiyueLevelScene | null;
  if (!level || !level.sys?.isActive()) {
    return { stage: 0, candy: 0, score: 0, hearts: 3, over: false };
  }
  const hearts = Math.max(0, level.player?.health ?? 0);
  const over = !!level.runOver || !!level.player?.isDead || !!level.gameCompleted;
  return {
    stage: level.stage | 0,
    candy: level.candy | 0,
    score: level.score | 0,
    hearts,
    over,
  };
});
