"""素材后处理：把生图结果规整成契约尺寸。

- 透明底角色/图标：去掉贴边纯色背景 → 按 alpha 裁边 → 等比缩放到目标画布 88% 内 → 居中合成到精确尺寸的透明画布。
- 背景图：等比放大后居中裁切到目标比例，再缩放到精确尺寸。

只用 Pillow，不引入 numpy。命令行：
    python postprocess.py in.png out.png 512 512 --transparent
"""
from __future__ import annotations

import argparse
from collections import deque
from io import BytesIO
from pathlib import Path

from PIL import Image

SPRITE_FILL = 0.88  # 主体占画布比例，契约要求“约八成”
EDGE_TOL = 18       # 贴边背景与纯白/纯色判定的容差（0-255）


def open_image(src: bytes | str | Path) -> Image.Image:
    if isinstance(src, (bytes, bytearray)):
        return Image.open(BytesIO(src)).convert("RGBA")
    return Image.open(src).convert("RGBA")


def _near(a: tuple[int, int, int, int], b: tuple[int, int, int, int], tol: int) -> bool:
    return all(abs(a[i] - b[i]) <= tol for i in range(3))


def remove_edge_background(img: Image.Image, tol: int = EDGE_TOL) -> Image.Image:
    """从四边向内做洪水填充，把与边角同色的连通区域置为透明。

    只处理“贴边连通”的区域，主体内部的同色细节不会被误删。
    """
    img = img.copy()
    w, h = img.size
    px = img.load()
    seeds = [(x, 0) for x in range(w)] + [(x, h - 1) for x in range(w)]
    seeds += [(0, y) for y in range(h)] + [(w - 1, y) for y in range(h)]
    refs = [px[x, y] for x, y in seeds if px[x, y][3] > 8]
    if not refs:
        return img
    # 取四角中出现最多的颜色当作背景色
    from collections import Counter
    bg = Counter(refs).most_common(1)[0][0]
    if bg[3] < 200:  # 边角本来就是半透明的，说明已经抠好
        return img

    seen = bytearray(w * h)
    q = deque()
    for x, y in seeds:
        i = y * w + x
        if not seen[i] and _near(px[x, y], bg, tol):
            seen[i] = 1
            q.append((x, y))
    while q:
        x, y = q.popleft()
        px[x, y] = (0, 0, 0, 0)
        for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
            if 0 <= nx < w and 0 <= ny < h:
                i = ny * w + nx
                if not seen[i] and _near(px[nx, ny], bg, tol):
                    seen[i] = 1
                    q.append((nx, ny))
    return img


def _trim_alpha(img: Image.Image, pad: int = 4, threshold: int = 24) -> Image.Image:
    """按 alpha 阈值裁边：忽略去底后残留的极淡柔光，避免主体被无意义地缩小。"""
    mask = img.getchannel("A").point(lambda v: 255 if v > threshold else 0)
    bbox = mask.getbbox()
    if not bbox:
        bbox = img.getbbox()
    if not bbox:
        return img
    l, t, r, b = bbox
    l, t = max(0, l - pad), max(0, t - pad)
    r, b = min(img.width, r + pad), min(img.height, b + pad)
    return img.crop((l, t, r, b))


def fit_sprite(img: Image.Image, w: int, h: int, fill: float = SPRITE_FILL, cutout: bool = True) -> Image.Image:
    if cutout:
        img = remove_edge_background(img)
    img = _trim_alpha(img)
    box_w, box_h = w * fill, h * fill
    scale = min(box_w / img.width, box_h / img.height)
    size = (max(1, round(img.width * scale)), max(1, round(img.height * scale)))
    img = img.resize(size, Image.LANCZOS)
    canvas = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    canvas.alpha_composite(img, ((w - size[0]) // 2, (h - size[1]) // 2))
    return canvas


def fit_background(img: Image.Image, w: int, h: int) -> Image.Image:
    target = w / h
    src = img.width / img.height
    if src > target:  # 太宽，裁左右
        new_w = round(img.height * target)
        left = (img.width - new_w) // 2
        img = img.crop((left, 0, left + new_w, img.height))
    else:            # 太高，裁上下
        new_h = round(img.width / target)
        if src < target:
            top = (img.height - new_h) // 2
            img = img.crop((0, top, img.width, top + new_h))
    return img.resize((w, h), Image.LANCZOS).convert("RGB")


def process(src: bytes | str | Path, out: str | Path, w: int, h: int, transparent: bool,
            fill: float = SPRITE_FILL) -> Path:
    img = open_image(src)
    result = fit_sprite(img, w, h, fill=fill) if transparent else fit_background(img, w, h)
    out = Path(out)
    out.parent.mkdir(parents=True, exist_ok=True)
    result.save(out, "PNG", optimize=True)
    return out


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("src")
    ap.add_argument("out")
    ap.add_argument("width", type=int)
    ap.add_argument("height", type=int)
    ap.add_argument("--transparent", action="store_true")
    ap.add_argument("--no-cutout", action="store_true", help="跳过贴边去底")
    args = ap.parse_args()
    if args.transparent:
        img = open_image(args.src)
        if not args.no_cutout:
            img = remove_edge_background(img)
        img = fit_sprite(img, args.width, args.height, cutout=False)
        Path(args.out).parent.mkdir(parents=True, exist_ok=True)
        img.save(args.out, "PNG", optimize=True)
    else:
        process(args.src, args.out, args.width, args.height, False)
    print(f"ok -> {args.out}")


if __name__ == "__main__":
    main()
