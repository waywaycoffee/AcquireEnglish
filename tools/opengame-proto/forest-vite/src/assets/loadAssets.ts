import * as THREE from 'three';

/** 与 forest-white/assets/DOUBAO_BRIEF.md 文件名契约一致 */
export const ASSET = {
  bgTd: 'wg-td-bg',
  bgPachinko: 'wg-pachinko-bg',
  bgHub: 'wg-hub-bg',
  pets: {
    sparkFrog: 'wg-pet-sparkFrog',
    dewMush: 'wg-pet-dewMush',
    leafCat: 'wg-pet-leafCat',
    pebbleBug: 'wg-pet-pebbleBug',
    voltPup: 'wg-pet-voltPup',
  } as Record<string, string>,
  mobSlime: 'wg-mob-slime',
  mobElite: 'wg-mob-slime-elite',
  mobBoss: 'wg-mob-boss',
  portal: 'wg-td-portal',
  pedestal: 'wg-td-pedestal',
  uiCandy: 'wg-ui-candy',
  uiMarble: 'wg-ui-marble',
  uiShard: 'wg-ui-shard',
  uiShield: 'wg-ui-shield',
};

const urlCache = new Map<string, string>();
const texCache = new Map<string, THREE.Texture | null>();

function candidates(base: string): string[] {
  return [`/assets/${base}.png`, `/assets/${base}.jpg`, `/assets/${base}.webp`];
}

export async function probeAssetUrl(base: string): Promise<string> {
  if (urlCache.has(base)) return urlCache.get(base)!;
  for (const url of candidates(base)) {
    const ok = await new Promise<boolean>((resolve) => {
      const img = new Image();
      img.onload = () => resolve(true);
      img.onerror = () => resolve(false);
      img.src = url;
    });
    if (ok) {
      urlCache.set(base, url);
      return url;
    }
  }
  urlCache.set(base, '');
  return '';
}

export async function loadTexture(base: string): Promise<THREE.Texture | null> {
  if (texCache.has(base)) return texCache.get(base)!;
  const url = await probeAssetUrl(base);
  if (!url) {
    texCache.set(base, null);
    return null;
  }
  const loader = new THREE.TextureLoader();
  const tex = await new Promise<THREE.Texture | null>((resolve) => {
    loader.load(
      url,
      (t) => {
        t.colorSpace = THREE.SRGBColorSpace;
        resolve(t);
      },
      undefined,
      () => resolve(null),
    );
  });
  texCache.set(base, tex);
  return tex;
}

export function getTex(base: string): THREE.Texture | null {
  return texCache.get(base) ?? null;
}

export function getUrl(base: string): string {
  return urlCache.get(base) ?? '';
}

export function spriteFromTex(tex: THREE.Texture, w: number, h: number): THREE.Sprite {
  const mat = new THREE.SpriteMaterial({ map: tex, transparent: true, depthWrite: false });
  const sp = new THREE.Sprite(mat);
  sp.scale.set(w, h, 1);
  return sp;
}

export async function preloadAll(): Promise<void> {
  const keys = [
    ASSET.bgTd,
    ASSET.bgPachinko,
    ASSET.bgHub,
    ...Object.values(ASSET.pets),
    ASSET.mobSlime,
    ASSET.mobElite,
    ASSET.mobBoss,
    ASSET.portal,
    ASSET.pedestal,
    ASSET.uiCandy,
    ASSET.uiMarble,
    ASSET.uiShard,
    ASSET.uiShield,
  ];
  await Promise.all(keys.map((k) => loadTexture(k)));
}
