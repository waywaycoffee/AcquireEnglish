/** Flutter rotating-game settle bridge (same channel contract as 酷跑森林). */
export type CiyueOverPayload = {
  type: 'over';
  layer: number;
  candy: number;
  score: number;
  hearts: number;
};

declare global {
  interface Window {
    AcquireKupao?: {
      setHeroDataUrl: (url: string) => void;
      tick: () => void;
      _reported?: boolean;
    };
    AcquireKupaoChannel?: { postMessage: (msg: string) => void };
    __ciyueState?: {
      stage: number;
      candy: number;
      score: number;
      hearts: number;
      over: boolean;
    };
  }
}

export function installFlutterBridge(getState: () => {
  stage: number;
  candy: number;
  score: number;
  hearts: number;
  over: boolean;
}): void {
  window.__ciyueState = getState();

  window.AcquireKupao = {
    _reported: false,
    setHeroDataUrl(url: string) {
      if (!url) return;
      const im = new Image();
      im.onload = () => {
        const scene = (window as any).__ciyueGame?.scene?.getScene?.('CiyueLevelScene');
        if (scene?.textures) {
          scene.textures.addImage('ciyue_player_live', im);
          const player = scene.player;
          if (player?.setTexture) {
            player.setTexture('ciyue_player_live');
            player.setDisplaySize(72, 72);
          }
        }
      };
      im.src = url;
    },
    tick() {
      const s = getState();
      window.__ciyueState = s;
      if (!s.over) {
        this._reported = false;
        return;
      }
      if (this._reported) return;
      this._reported = true;
      const payload: CiyueOverPayload = {
        type: 'over',
        layer: s.stage | 0,
        candy: s.candy | 0,
        score: s.score | 0,
        hearts: s.hearts | 0,
      };
      try {
        window.AcquireKupaoChannel?.postMessage(JSON.stringify(payload));
      } catch {
        /* ignore */
      }
    },
  };
}
