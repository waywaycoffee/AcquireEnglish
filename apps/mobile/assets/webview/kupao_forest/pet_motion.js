// Shared by the two bundled games. Flutter supplies only the equipped pet.
(() => {
  const bridge = window.AcquireKupao;
  if (!bridge || bridge.setPetSheet) return;
  const sheets = new Map();
  bridge.setPetSheet = (action, url, circular) => {
    const image = new Image();
    image.onload = () => {
      if (image.width === image.height && image.width % 5 === 0)
        sheets.set(action, { image, circular });
    };
    image.src = url;
  };
  bridge.drawPet = (ctx, action, phase, x, y, size) => {
    const sheet = sheets.get(action) || sheets.get('idle');
    if (!sheet) return false;
    const frame = Math.max(0, Math.min(24, Math.floor(phase * 25)));
    const side = sheet.image.width / 5;
    ctx.save();
    if (sheet.circular) {
      ctx.beginPath();
      ctx.arc(x + size / 2, y + size / 2, size / 2, 0, Math.PI * 2);
      ctx.clip();
    }
    ctx.drawImage(sheet.image, (frame % 5) * side, Math.floor(frame / 5) * side,
      side, side, x, y, size, size);
    ctx.restore();
    return true;
  };

  if (!window.__ciyueGame) return;
  // The level can be created after the Flutter page-finished callback.
  // Update one texture on the game's existing clock, including after a restart.
  const tick = bridge.tick;
  const key = 'forest_pet_motion';
  let texture, lastFrame, lastPlayer, previous, start, reaction, lastSheet;
  bridge.tick = function () {
    tick.call(this);
    const scene = window.__ciyueGame.scene.getScene('CiyueLevelScene');
    const player = scene?.player;
    const state = window.__ciyueState;
    if (!player?.active || !state || !sheets.has('idle')) return;
    const now = scene.time.now;
    if (lastPlayer !== player) {
      previous = null;
      reaction = null;
      lastPlayer = player;
      lastFrame = -1;
    }
    if (previous && (state.hearts < previous.hearts || state.stage > previous.stage || state.score > previous.score)) {
      reaction = state.hearts < previous.hearts ? 'hurt' : 'love';
      start = now;
    }
    previous = state;
    if (now - start > 820) reaction = null;
    const jump = player.body?.velocity.y < -80;
    const action = reaction || (jump ? 'attack' : 'idle');
    const phase = reaction ? (now - start) / 820 : (now % 2500) / 2500;
    const frame = Math.floor(phase * 25);
    const sheet = sheets.get(action) || sheets.get('idle');
    if (!texture) texture = scene.textures.createCanvas(key, 112, 112);
    if (!texture) return;
    if (lastFrame !== frame || lastSheet !== sheet) {
      const ctx = texture.getContext();
      ctx.clearRect(0, 0, 112, 112);
      bridge.drawPet(ctx, action, phase, 0, 0, 112);
      texture.refresh();
      lastFrame = frame;
      lastSheet = sheet;
    }
    if (player.texture.key !== key) {
      player.setTexture(key);
      player.setDisplaySize(72, 72);
    }
  };
})();
