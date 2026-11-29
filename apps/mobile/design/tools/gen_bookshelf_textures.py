"""Generate bookcloth weave for 立体书籍 covers (assets/img/bookshelf/).

Wood oak shelf textures are cancelled (2026-11-29) — do not regenerate
oak_horizontal.jpg / oak_vertical.jpg for the reading entry.

Pure Pillow so it runs without numpy:  python gen_bookshelf_textures.py
"""

from __future__ import annotations

import random
from pathlib import Path

from PIL import Image, ImageChops, ImageEnhance, ImageFilter

OUT = Path(__file__).resolve().parents[2] / "assets" / "img" / "bookshelf"


def cloth(size: int = 256, seed: int = 9) -> Image.Image:
    """Neutral-gray bookcloth weave; used with BlendMode.overlay on covers."""
    random.seed(seed)
    n = Image.effect_noise((size, size), 38).filter(ImageFilter.GaussianBlur(0.5))
    weave = Image.new("L", (size, size), 128)
    px = weave.load()
    for y in range(size):
        for x in range(size):
            px[x, y] = 128 + (10 if (x % 3 == 0) else 0) - (8 if (y % 3 == 0) else 0)
    out = ImageChops.blend(n, weave, 0.55)
    return ImageEnhance.Contrast(out).enhance(0.45)


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    cloth().save(OUT / "bookcloth.png")
    # Remove legacy oak planks if present so they never re-ship in the APK.
    for stale in ("oak_horizontal.jpg", "oak_vertical.jpg"):
        p = OUT / stale
        if p.exists():
            p.unlink()
            print("removed", stale)
    for p in sorted(OUT.iterdir()):
        print(p.name, p.stat().st_size)


if __name__ == "__main__":
    main()
