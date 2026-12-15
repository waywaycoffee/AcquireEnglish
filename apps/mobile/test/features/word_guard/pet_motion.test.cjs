const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const folder = path.resolve(__dirname, '../../../assets/webview/kupao_forest');
const source = fs.readFileSync(path.join(folder, 'pet_motion.js'), 'utf8');

function load(scene) {
  const frames = [];
  const ctx = {
    clearRect() {}, save() {}, restore() {}, beginPath() {}, arc() {}, clip() {},
    drawImage(image, x, y) { frames.push([image.id, x, y]); },
  };
  const window = {
    AcquireKupao: {
      ticks: 0,
      tick() { this.ticks++; },
    },
    __ciyueGame: scene && { scene: { getScene: () => scene } },
  };
  class Image {
    set src(id) {
      this.id = id;
      this.width = this.height = 560;
      this.onload();
    }
  }
  vm.runInNewContext(source, { window, Image });
  return { window, bridge: window.AcquireKupao, ctx, frames };
}

test('runner uses all 25 frames and can fall back before the sheet loads', () => {
  const html = fs.readFileSync(path.join(folder, 'index.html'), 'utf8');
  new vm.Script(html.split('<script>')[1].split('</script>')[0]);
  const { bridge, ctx, frames } = load();
  assert.equal(bridge.drawPet(ctx, 'hurt', 0, 0, 0, 72), false);
  bridge.setPetSheet('idle', 'pet', false);
  for (let n = 0; n < 25; n++) {
    bridge.drawPet(ctx, 'idle', n / 25, 0, 0, 72);
    assert.deepEqual(frames[n], ['pet', n % 5 * 112, Math.floor(n / 5) * 112]);
  }
  bridge.setPetSheet('hurt', 'hurt', true);
  bridge.drawPet(ctx, 'hurt', 1, 0, 0, 72);
  assert.deepEqual(frames.at(-1), ['hurt', 448, 448]);
});

test('jump, damage, progress and restart keep the original settlement tick', () => {
  const scene = { time: { now: 0 } };
  const { window, bridge, ctx, frames } = load(scene);
  scene.textures = { createCanvas: () => ({ getContext: () => ctx, refresh() {} }) };
  const player = () => ({
    active: true, texture: {}, body: { velocity: { y: 0 } },
    setTexture(key) { this.texture.key = key; }, setDisplaySize() {},
  });
  for (const action of ['idle', 'attack', 'love', 'hurt'])
    bridge.setPetSheet(action, action, action !== 'idle');
  const step = (hearts, score) => {
    window.__ciyueState = { hearts, score, stage: 1 };
    scene.time.now += 120;
    bridge.tick();
    return frames.at(-1)?.[0];
  };
  assert.equal(step(3, 0), undefined);
  scene.player = player();
  assert.equal(step(3, 0), 'idle');
  scene.player.body.velocity.y = -250;
  assert.equal(step(3, 0), 'attack');
  assert.equal(step(2, 0), 'hurt');
  assert.equal(step(2, 1), 'love');
  scene.player = player();
  assert.equal(step(3, 0), 'idle');
  assert.equal(bridge.ticks, 6);
});
