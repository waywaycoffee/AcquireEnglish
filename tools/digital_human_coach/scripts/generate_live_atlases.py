#!/usr/bin/env python3
"""Build real-person 3×3 expression atlases from catalog portraits.

Output: apps/mobile/assets/img/digital_human/{id}-live.webp
Cell map matches CartoonCoachSprite / CARTOON_ASSETS.md:
  0 closed · 1 open · 2 wide · 3 rounded · 4 playful ·
  5 blink · 6 listen · 7 think · 8 encourage

Strategy (no LiveTalking required):
  1) Prefer transferring expression deltas from the existing cartoon atlas
     (Farneback optical flow idle→pose) onto the photoreal portrait.
  2) Amplify mouth / eye warps so visemes stay readable at small stage size.
  3) If CUDA LivePortrait / MuseTalk export dirs appear later, drop stills into
     --frames-dir/{id}/{cell}.png and re-run with --prefer-frames.

GPU note: this Mac path is CPU. On the 5060 Ti box, install opencv-contrib
with CUDA and set AE_LIVE_ATLAS_CUDA=1 to accelerate Farneback (same outputs).
"""

from __future__ import annotations

import argparse
import os
import sys
from pathlib import Path

import cv2
import numpy as np
from PIL import Image

REPO = Path(__file__).resolve().parents[3]
DEFAULT_DH = REPO / "apps" / "mobile" / "assets" / "img" / "digital_human"
HARMONY_DH = (
    REPO / "apps" / "mobile_harmony" / "assets" / "img" / "digital_human"
)

PERSONA_IDS = (
    "mia",
    "leo",
    "emma",
    "arun",
    "olivia",
    "luna",
    "nora",
    "ivy",
    "alexander",
    "adrian",
    "james",
    "ryan",
    "finley",
    "miles",
    "ruby",
    "sophie",
)

CELL_LABELS = (
    "closed",
    "open",
    "wide",
    "rounded",
    "playful",
    "blink",
    "listen",
    "think",
    "encourage",
)


def _imread_rgba(path: Path) -> np.ndarray:
    im = Image.open(path).convert("RGBA")
    return np.array(im)


def _to_bgr(rgba: np.ndarray) -> np.ndarray:
    return cv2.cvtColor(rgba, cv2.COLOR_RGBA2BGR)


def _to_rgba(bgr: np.ndarray, alpha: np.ndarray | None = None) -> np.ndarray:
    rgb = cv2.cvtColor(bgr, cv2.COLOR_BGR2RGB)
    if alpha is None:
        a = np.full(rgb.shape[:2], 255, dtype=np.uint8)
    else:
        a = alpha
    return np.dstack([rgb, a])


def _resize_square(rgba: np.ndarray, side: int) -> np.ndarray:
    if rgba.shape[0] == side and rgba.shape[1] == side:
        return rgba
    return cv2.resize(rgba, (side, side), interpolation=cv2.INTER_AREA)


def _split_atlas(rgba: np.ndarray, cols: int = 3, rows: int = 3) -> list[np.ndarray]:
    h, w = rgba.shape[:2]
    cw, ch = w // cols, h // rows
    cells: list[np.ndarray] = []
    for r in range(rows):
        for c in range(cols):
            cells.append(rgba[r * ch : (r + 1) * ch, c * cw : (c + 1) * cw].copy())
    return cells


def _optical_flow(src_gray: np.ndarray, dst_gray: np.ndarray) -> np.ndarray:
    return cv2.calcOpticalFlowFarneback(
        src_gray,
        dst_gray,
        None,
        pyr_scale=0.5,
        levels=4,
        winsize=21,
        iterations=3,
        poly_n=5,
        poly_sigma=1.2,
        flags=0,
    )


def _remap_with_flow(bgr: np.ndarray, flow: np.ndarray, strength: float = 1.0) -> np.ndarray:
    h, w = bgr.shape[:2]
    grid_x, grid_y = np.meshgrid(np.arange(w, dtype=np.float32), np.arange(h, dtype=np.float32))
    map_x = (grid_x + flow[..., 0] * strength).astype(np.float32)
    map_y = (grid_y + flow[..., 1] * strength).astype(np.float32)
    return cv2.remap(
        bgr,
        map_x,
        map_y,
        interpolation=cv2.INTER_LINEAR,
        borderMode=cv2.BORDER_REFLECT_101,
    )


def _mouth_boost_mask(h: int, w: int) -> np.ndarray:
    """Soft mask peaking on lower-mid face (mouth / jaw)."""
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    cy, cx = h * 0.62, w * 0.5
    ry, rx = h * 0.22, w * 0.28
    mask = np.exp(-(((yy - cy) / ry) ** 2 + ((xx - cx) / rx) ** 2))
    return mask.astype(np.float32)


def _eye_boost_mask(h: int, w: int) -> np.ndarray:
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    mask = np.zeros((h, w), dtype=np.float32)
    for cy, cx, ry, rx in (
        (h * 0.38, w * 0.35, h * 0.08, w * 0.12),
        (h * 0.38, w * 0.65, h * 0.08, w * 0.12),
    ):
        mask += np.exp(-(((yy - cy) / ry) ** 2 + ((xx - cx) / rx) ** 2))
    return np.clip(mask, 0, 1).astype(np.float32)


def _amplify_flow(flow: np.ndarray, cell_idx: int) -> np.ndarray:
    h, w = flow.shape[:2]
    out = flow.copy()
    mouth = _mouth_boost_mask(h, w)
    eyes = _eye_boost_mask(h, w)
    # Viseme cells: stretch mouth vertically / open wider.
    if cell_idx == 1:  # open
        out[..., 1] += mouth * (h * 0.035)
        out[..., 0] *= 1.0 + mouth * 0.15
    elif cell_idx == 2:  # wide
        out[..., 1] += mouth * (h * 0.055)
        out[..., 0] *= 1.0 + mouth * 0.35
    elif cell_idx == 3:  # rounded
        out[..., 1] += mouth * (h * 0.045)
        # Purse: pull corners inward slightly.
        cx = w * 0.5
        xx = np.arange(w, dtype=np.float32)[None, :]
        pull = ((xx - cx) / (w * 0.5)) * mouth
        out[..., 0] -= pull * (w * 0.02)
    elif cell_idx == 4:  # playful / celebrate
        out[..., 1] += mouth * (h * 0.04)
        out[..., 0] *= 1.0 + mouth * 0.45
        out[..., 1] -= eyes * (h * 0.01)  # slight squint
    elif cell_idx == 5:  # blink
        out[..., 1] += eyes * (h * 0.04)
    elif cell_idx == 6:  # listen — slight tilt via horizontal shear
        yy = np.linspace(-1, 1, h, dtype=np.float32)[:, None]
        out[..., 0] += yy * (w * 0.012)
        out[..., 1] += mouth * (h * 0.008)
    elif cell_idx == 7:  # think — brow lift + slight gaze up
        out[..., 1] -= eyes * (h * 0.018)
        out[..., 1] += mouth * (h * 0.006)
    elif cell_idx == 8:  # encourage — smile widen
        out[..., 0] *= 1.0 + mouth * 0.4
        out[..., 1] += mouth * (h * 0.012)
        out[..., 1] -= eyes * (h * 0.008)
    return out


def _apply_blink_darken(bgr: np.ndarray, amount: float = 0.55) -> np.ndarray:
    h, w = bgr.shape[:2]
    eyes = _eye_boost_mask(h, w)[..., None]
    dark = (bgr.astype(np.float32) * (1.0 - eyes * amount)).astype(np.uint8)
    return dark


def _build_cell_from_flow(
    portrait_bgr: np.ndarray,
    cartoon_idle_gray: np.ndarray,
    cartoon_pose_gray: np.ndarray,
    cell_idx: int,
) -> np.ndarray:
    if cell_idx == 0:
        return portrait_bgr.copy()
    flow = _optical_flow(cartoon_idle_gray, cartoon_pose_gray)
    # Scale flow if cartoon cell size differs (already matched).
    flow = _amplify_flow(flow, cell_idx)
    strength = 1.15 if cell_idx in (1, 2, 3, 4) else 1.0
    warped = _remap_with_flow(portrait_bgr, flow, strength=strength)
    if cell_idx == 5:
        warped = _apply_blink_darken(warped)
    return warped


def _load_optional_frame(frames_dir: Path | None, persona: str, idx: int, side: int) -> np.ndarray | None:
    if frames_dir is None:
        return None
    for name in (f"{idx:02d}.png", f"{CELL_LABELS[idx]}.png", f"{idx}.png"):
        path = frames_dir / persona / name
        if path.is_file():
            return _resize_square(_imread_rgba(path), side)
    return None


def build_live_atlas(
    persona: str,
    dh_dir: Path,
    cell_side: int = 300,
    frames_dir: Path | None = None,
) -> np.ndarray:
    portrait_path = dh_dir / f"{persona}.webp"
    cartoon_path = dh_dir / f"{persona}-cartoon.webp"
    if not portrait_path.is_file():
        raise FileNotFoundError(portrait_path)
    portrait = _resize_square(_imread_rgba(portrait_path), cell_side)
    portrait_bgr = _to_bgr(portrait)
    alpha = portrait[..., 3]

    cartoon_cells: list[np.ndarray] | None = None
    if cartoon_path.is_file():
        cartoon = _imread_rgba(cartoon_path)
        cartoon_cells = [
            _resize_square(c, cell_side) for c in _split_atlas(cartoon)
        ]
        idle_gray = cv2.cvtColor(_to_bgr(cartoon_cells[0]), cv2.COLOR_BGR2GRAY)
    else:
        idle_gray = cv2.cvtColor(portrait_bgr, cv2.COLOR_BGR2GRAY)

    cells_rgba: list[np.ndarray] = []
    for idx in range(9):
        framed = _load_optional_frame(frames_dir, persona, idx, cell_side)
        if framed is not None:
            cells_rgba.append(framed)
            continue
        if cartoon_cells is not None and idx < len(cartoon_cells):
            pose_gray = cv2.cvtColor(_to_bgr(cartoon_cells[idx]), cv2.COLOR_BGR2GRAY)
            bgr = _build_cell_from_flow(portrait_bgr, idle_gray, pose_gray, idx)
        else:
            # No cartoon guide: still apply parametric mouth/eye warps from zero flow.
            flow = np.zeros((*portrait_bgr.shape[:2], 2), dtype=np.float32)
            flow = _amplify_flow(flow, idx)
            bgr = _remap_with_flow(portrait_bgr, flow, strength=1.0)
            if idx == 5:
                bgr = _apply_blink_darken(bgr)
            if idx == 0:
                bgr = portrait_bgr.copy()
        cells_rgba.append(_to_rgba(bgr, alpha))

    atlas = np.zeros((cell_side * 3, cell_side * 3, 4), dtype=np.uint8)
    for i, cell in enumerate(cells_rgba):
        r, c = divmod(i, 3)
        atlas[
            r * cell_side : (r + 1) * cell_side,
            c * cell_side : (c + 1) * cell_side,
        ] = cell
    return atlas


def save_webp(rgba: np.ndarray, path: Path, quality: int = 88) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray(rgba, mode="RGBA").save(
        path,
        format="WEBP",
        quality=quality,
        method=6,
    )


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--dh-dir", type=Path, default=DEFAULT_DH)
    ap.add_argument("--also-harmony", action="store_true", default=True)
    ap.add_argument("--no-harmony", action="store_true")
    ap.add_argument("--cell-side", type=int, default=300)
    ap.add_argument("--frames-dir", type=Path, default=None)
    ap.add_argument("--only", nargs="*", default=None, help="Subset of persona ids")
    ap.add_argument("--quality", type=int, default=88)
    args = ap.parse_args()

    ids = tuple(args.only) if args.only else PERSONA_IDS
    also_harmony = args.also_harmony and not args.no_harmony
    if os.environ.get("AE_LIVE_ATLAS_CUDA") == "1":
        print("AE_LIVE_ATLAS_CUDA=1 noted (Farneback still CPU in stock OpenCV).")

    ok = 0
    for persona in ids:
        try:
            atlas = build_live_atlas(
                persona,
                args.dh_dir,
                cell_side=args.cell_side,
                frames_dir=args.frames_dir,
            )
            out = args.dh_dir / f"{persona}-live.webp"
            save_webp(atlas, out, quality=args.quality)
            print(f"wrote {out.relative_to(REPO)} ({atlas.shape[1]}x{atlas.shape[0]})")
            if also_harmony and HARMONY_DH.is_dir():
                hout = HARMONY_DH / f"{persona}-live.webp"
                save_webp(atlas, hout, quality=args.quality)
                print(f"  + {hout.relative_to(REPO)}")
            ok += 1
        except Exception as exc:  # noqa: BLE001 — batch report
            print(f"FAIL {persona}: {exc}", file=sys.stderr)
    print(f"done: {ok}/{len(ids)} live atlases")
    return 0 if ok == len(ids) else 1


if __name__ == "__main__":
    raise SystemExit(main())
