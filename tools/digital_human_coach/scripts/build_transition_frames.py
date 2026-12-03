#!/usr/bin/env python3
"""表情过渡帧（光流中割）：neutral → 目标表情的中间态。

网格法只有 8 张表情静帧，切换本质是 A→B 的整帧替换。交叉淡入能把硬切变成
渐变，但两张脸的五官位置不同，混出来会出现"两个鼻子"的鬼影。这里用光流把
neutral 帧的各像素**搬到**目标表情的位置后再混，中间态是真正形变过的脸。

做法（双向光流）：
1. Farneback 求 A→B、B→A 两个稠密光流；
2. 用 A→B 把 A 推到 t，用 B→A 把 B 退回 1-t；
3. 按 t 混合两张形变结果。

t=0.5 出一张 `face_<expr>_mouth<L>_mid.webp`（480px），端上按
neutral → mid → expr 三段切换，总时长仍约 220ms。

用法：
  python build_transition_frames.py <assets_root> [--chars james,emma] [--size 480]
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

import cv2
import numpy as np
from PIL import Image

EXPRESSIONS = [
    "neutral",
    "praise",
    "correct",
    "think",
    "expect",
    "demo",
    "aha",
    "empathy",
]
MOUTH_LEVELS = (0, 1, 2)
MAX_LEVEL = {"correct": 1, "empathy": 1}
# 只给这些表情做过渡帧：neutral 是起点，其余 7 个都是落点。
TARGETS = [e for e in EXPRESSIONS if e != "neutral"]


def _load(path: Path, size: int) -> np.ndarray:
    img = Image.open(path).convert("RGB")
    if img.size != (size, size):
        img = img.resize((size, size), Image.LANCZOS)
    return np.asarray(img)[:, :, ::-1].astype(np.float32)  # RGB -> BGR


def _flow(src: np.ndarray, dst: np.ndarray) -> np.ndarray:
    """DIS 稠密光流（中档）。

    比 Farneback 在眼镜框、眉毛这类细结构上稳，位移场更连贯，
    所以中间帧不会出现"两副眼镜"。代价是单帧慢约 2 倍，离线跑可以接受。
    """
    g1 = cv2.cvtColor(src.astype(np.uint8), cv2.COLOR_BGR2GRAY)
    g2 = cv2.cvtColor(dst.astype(np.uint8), cv2.COLOR_BGR2GRAY)
    dis = cv2.DISOpticalFlow_create(cv2.DISOPTICAL_FLOW_PRESET_MEDIUM)
    dis.setUseSpatialPropagation(True)
    return dis.calc(g1, g2, None)


def _warp(img: np.ndarray, flow: np.ndarray, t: float) -> np.ndarray:
    h, w = flow.shape[:2]
    grid_x, grid_y = np.meshgrid(np.arange(w, dtype=np.float32), np.arange(h, dtype=np.float32))
    map_x = grid_x + flow[..., 0] * t
    map_y = grid_y + flow[..., 1] * t
    return cv2.remap(
        img,
        map_x,
        map_y,
        interpolation=cv2.INTER_LINEAR,
        borderMode=cv2.BORDER_REFLECT,
    )


def _align(dst: np.ndarray, ref: np.ndarray) -> np.ndarray:
    """先把 B 做一次全局平移对齐到 A。

    同一角色的三档口型与八表情是分别取景的，构图差 1–3px；不做对齐的话，
    光流会把这点整体位移当成"头发边缘在动"，混出来就是半透明重影。
    """
    g1 = cv2.cvtColor(ref.astype(np.uint8), cv2.COLOR_BGR2GRAY)
    g2 = cv2.cvtColor(dst.astype(np.uint8), cv2.COLOR_BGR2GRAY)
    shift, _ = cv2.phaseCorrelate(np.float32(g1), np.float32(g2))
    if abs(shift[0]) > 8 or abs(shift[1]) > 8:
        return dst  # 位移过大视为不同构图，别硬对
    mat = np.float32([[1, 0, -shift[0]], [0, 1, -shift[1]]])
    return cv2.warpAffine(
        dst, mat, (dst.shape[1], dst.shape[0]),
        flags=cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE,
    )


def _face_region(shape: tuple[int, int], feather: float = 0.07) -> np.ndarray:
    """脸部软椭圆先验。

    取景统一按 person bbox + HEAD_RATIO 归一化过，所以脸大致落在画面上半部中央。
    椭圆之外的发丝、衣领、背景一律不参与混合——那些区域本来就没变，混了只会糊。
    """
    h, w = shape
    ys, xs = np.mgrid[0:h, 0:w].astype(np.float32)
    cx, cy = w * 0.5, h * 0.40
    rx, ry = w * 0.26, h * 0.31
    r = np.sqrt(((xs - cx) / rx) ** 2 + ((ys - cy) / ry) ** 2)
    soft = np.clip((1.0 - r) / feather, 0.0, 1.0)
    return cv2.GaussianBlur(soft, (0, 0), 6)[..., None]


def _change_mask(a: np.ndarray, b: np.ndarray) -> np.ndarray:
    """只在"表情真的变了"的区域混合。

    发丝、肩膀、背景在三张帧里几乎一致，混它们只会产生重影；真正需要形变的
    是眉、眼、嘴角、下颌。用两帧差异的软化版本当权重，等于自动找出这块区域。
    """
    d = np.abs(a - b).max(axis=2)
    d = cv2.GaussianBlur(d, (0, 0), 9)
    m = np.clip((d - 6.0) / 22.0, 0.0, 1.0)
    m = cv2.GaussianBlur(m, (0, 0), 11)
    return m[..., None] * _face_region(a.shape[:2])


def mix(a: np.ndarray, b: np.ndarray, t: float = 0.55) -> np.ndarray:
    """只用 A 的内容按 A→B 的位移场推到 t，不混入 B 的像素。

    两张脸混色是"重影"的来源：眼镜框、眉毛这些高对比细边一旦各贡献 50%，
    中间帧就会出现两副眼镜。只搬运 A 的像素，等于让五官沿真实位移走到半路，
    边缘始终只有一份，因此中间帧是清楚的，只是形变到一半。
    表情的"颜色/明暗"差异交给端上 150ms 的交叉淡入收尾。
    """
    b = _align(b, a)
    flow = _flow(a, b)
    warp_a = _warp(a, flow, t)
    m = _change_mask(a, b)
    out = a * (1.0 - m) + warp_a * m
    # 位移场在头发内部不可靠，轻度混合保证不出现撕裂线。
    out = cv2.GaussianBlur(out, (0, 0), 0.6)
    return np.clip(out, 0, 255).astype(np.uint8)


def build_one(char_dir: Path, size: int, overwrite: bool) -> list[str]:
    made: list[str] = []
    neutral_dir = char_dir
    for expr in TARGETS:
        for level in MOUTH_LEVELS:
            if level > MAX_LEVEL.get(expr, 2):
                continue
            dst = char_dir / f"face_{expr}_mouth{level}_mid.webp"
            if dst.exists() and not overwrite:
                continue
            src_a = neutral_dir / f"face_neutral_mouth{level}.webp"
            src_b = char_dir / f"face_{expr}_mouth{level}.webp"
            if not src_a.exists() or not src_b.exists():
                print(f"  skip {char_dir.name}/{expr}/{level}: missing frame", file=sys.stderr)
                continue
            a = _load(src_a, size)
            b = _load(src_b, size)
            mid = mix(a, b, 0.5)
            Image.fromarray(mid[:, :, ::-1]).save(dst, "WEBP", quality=86, method=6)
            made.append(dst.name)
    return made


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("assets_root", help="apps/mobile/assets/img/digital_human")
    ap.add_argument("--chars", default="", help="只处理这些角色，逗号分隔")
    ap.add_argument("--size", type=int, default=480, help="过渡帧边长（展示尺寸内，省体积）")
    ap.add_argument("--overwrite", action="store_true")
    args = ap.parse_args()

    root = Path(args.root) if hasattr(args, "root") else Path(args.assets_root)
    chars = [c.strip() for c in args.chars.split(",") if c.strip()]
    dirs = [d for d in sorted(root.iterdir()) if d.is_dir() and (chars == [] or d.name in chars)]
    if not dirs:
        print(f"no character dirs under {root}", file=sys.stderr)
        return 1

    total = 0
    for d in dirs:
        made = build_one(d, args.size, args.overwrite)
        total += len(made)
        print(f"{d.name}: {len(made)} mid frames")
    print(f"total {total}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
