#!/usr/bin/env python3
"""Build real-person 3×3 expression atlases from catalog portraits.

Output: apps/mobile/assets/img/digital_human/{id}-live.webp
Cell map matches CartoonCoachSprite / CARTOON_ASSETS.md:
  0 closed · 1 open · 2 wide · 3 rounded · 4 playful ·
  5 blink · 6 listen · 7 think · 8 encourage

Strategy (no LiveTalking required):
  1) Prefer optional stills from --frames-dir/{id}/{cell}.png (LivePortrait etc.).
  2) Else transfer cartoon idle→pose Farneback flow, but ONLY inside mouth / eye /
     face falloff masks (full-face unmasked flow caused melt + eye blackouts).
  3) Add parametric boosts; blink uses eyelid warp only (no darken paint).
  4) Blend warped result toward the original so cells stay photoreal.

GPU note: this Mac path is CPU. On the 5060 Ti box the same script runs; set
AE_LIVE_ATLAS_CUDA=1 only as a future hook (outputs identical today).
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


def _gaussian_blob(h: int, w: int, cy: float, cx: float, ry: float, rx: float) -> np.ndarray:
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    return np.exp(-(((yy - cy) / max(ry, 1e-3)) ** 2 + ((xx - cx) / max(rx, 1e-3)) ** 2)).astype(
        np.float32
    )


def _mouth_mask(h: int, w: int) -> np.ndarray:
    return _gaussian_blob(h, w, h * 0.64, w * 0.5, h * 0.14, w * 0.22)


def _eye_mask(h: int, w: int) -> np.ndarray:
    left = _gaussian_blob(h, w, h * 0.40, w * 0.36, h * 0.055, w * 0.09)
    right = _gaussian_blob(h, w, h * 0.40, w * 0.64, h * 0.055, w * 0.09)
    return np.clip(left + right, 0, 1)


def _brow_mask(h: int, w: int) -> np.ndarray:
    left = _gaussian_blob(h, w, h * 0.32, w * 0.36, h * 0.04, w * 0.10)
    right = _gaussian_blob(h, w, h * 0.32, w * 0.64, h * 0.04, w * 0.10)
    return np.clip(left + right, 0, 1)


def _face_falloff(h: int, w: int) -> np.ndarray:
    """Keep warps inside the head; protect hair / shoulders / background."""
    return _gaussian_blob(h, w, h * 0.48, w * 0.5, h * 0.42, w * 0.36)


def _remap(bgr: np.ndarray, flow: np.ndarray) -> np.ndarray:
    h, w = bgr.shape[:2]
    # Hard clamp so a bad cell cannot melt the face.
    flow = np.clip(flow, -h * 0.09, h * 0.09)
    grid_x, grid_y = np.meshgrid(np.arange(w, dtype=np.float32), np.arange(h, dtype=np.float32))
    map_x = (grid_x + flow[..., 0]).astype(np.float32)
    map_y = (grid_y + flow[..., 1]).astype(np.float32)
    return cv2.remap(
        bgr,
        map_x,
        map_y,
        interpolation=cv2.INTER_LINEAR,
        borderMode=cv2.BORDER_REFLECT_101,
    )


def _blend(src: np.ndarray, warped: np.ndarray, amount: float) -> np.ndarray:
    a = float(np.clip(amount, 0.0, 1.0))
    out = src.astype(np.float32) * (1.0 - a) + warped.astype(np.float32) * a
    return np.clip(out, 0, 255).astype(np.uint8)


def _parametric_flow(h: int, w: int, cell_idx: int) -> np.ndarray:
    """Readable pose deltas without transferring cartoon artifacts."""
    flow = np.zeros((h, w, 2), dtype=np.float32)
    if cell_idx == 0:
        return flow

    mouth = _mouth_mask(h, w)
    eyes = _eye_mask(h, w)
    brows = _brow_mask(h, w)
    face = _face_falloff(h, w)
    xx = np.linspace(-1.0, 1.0, w, dtype=np.float32)[None, :]
    yy = np.linspace(-1.0, 1.0, h, dtype=np.float32)[:, None]

    if cell_idx == 1:  # open
        flow[..., 1] += mouth * face * (h * 0.055)
        flow[..., 0] += xx * mouth * face * (w * 0.012)
    elif cell_idx == 2:  # wide
        flow[..., 1] += mouth * face * (h * 0.078)
        flow[..., 0] += xx * mouth * face * (w * 0.030)
    elif cell_idx == 3:  # rounded / purse
        flow[..., 1] += mouth * face * (h * 0.060)
        flow[..., 0] -= xx * mouth * face * (w * 0.028)
    elif cell_idx == 4:  # playful / celebrate
        flow[..., 1] += mouth * face * (h * 0.065)
        flow[..., 0] += xx * mouth * face * (w * 0.036)
        flow[..., 1] += eyes * face * (h * 0.018)
    elif cell_idx == 5:  # blink handled by _blink_flow
        pass
    elif cell_idx == 6:  # listen — head tilt + soft smile
        flow[..., 0] += yy * face * (w * 0.028)
        flow[..., 1] += xx * face * (h * 0.010)
        flow[..., 1] += mouth * face * (h * 0.010)
    elif cell_idx == 7:  # think — brows up, gaze up/side
        flow[..., 1] -= brows * face * (h * 0.022)
        flow[..., 1] -= eyes * face * (h * 0.012)
        flow[..., 0] += face * (w * 0.010)
        flow[..., 1] += mouth * face * (h * 0.006)
    elif cell_idx == 8:  # encourage — smile widen
        flow[..., 0] += xx * mouth * face * (w * 0.034)
        flow[..., 1] += mouth * face * (h * 0.022)
        flow[..., 1] += eyes * face * (h * 0.012)

    # Smooth flow to kill single-pixel tears.
    flow[..., 0] = cv2.GaussianBlur(flow[..., 0], (0, 0), 1.8)
    flow[..., 1] = cv2.GaussianBlur(flow[..., 1], (0, 0), 1.8)
    return flow


def _blink_flow(h: int, w: int) -> np.ndarray:
    """Close lids by pulling upper lid down / lower lid up — no color paint."""
    flow = np.zeros((h, w, 2), dtype=np.float32)
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    # Tight eye ellipses only — never bleed into nose / mustache / mouth.
    for cy, cx in ((h * 0.395, w * 0.355), (h * 0.395, w * 0.645)):
        ry, rx = h * 0.038, w * 0.072
        eye = np.exp(-(((yy - cy) / ry) ** 2 + ((xx - cx) / rx) ** 2)).astype(np.float32)
        toward = np.sign(yy - cy)
        flow[..., 1] += eye * toward * (h * 0.026)
        flow[..., 1] += eye * (h * 0.010)
    # Tiny blur so lids soft-close without dragging surrounding face.
    flow[..., 0] = cv2.GaussianBlur(flow[..., 0], (0, 0), 0.8)
    flow[..., 1] = cv2.GaussianBlur(flow[..., 1], (0, 0), 0.8)
    return flow


def _optical_flow(src_gray: np.ndarray, dst_gray: np.ndarray) -> np.ndarray:
    return cv2.calcOpticalFlowFarneback(
        src_gray,
        dst_gray,
        None,
        pyr_scale=0.5,
        levels=4,
        winsize=19,
        iterations=3,
        poly_n=5,
        poly_sigma=1.1,
        flags=0,
    )


def _region_mask(h: int, w: int, cell_idx: int) -> np.ndarray:
    """Where cartoon flow is allowed to affect the photoreal portrait."""
    face = _face_falloff(h, w)
    mouth = _mouth_mask(h, w)
    eyes = _eye_mask(h, w)
    brows = _brow_mask(h, w)
    if cell_idx in (1, 2, 3, 4, 8):
        return np.clip(mouth * 1.0 + eyes * 0.25, 0, 1) * face
    if cell_idx == 5:
        return eyes * face
    if cell_idx == 6:
        # Mild head tilt only — avoid cheek melt from full-face cartoon flow.
        return face * 0.45
    if cell_idx == 7:
        return np.clip(brows * 0.85 + eyes * 0.35 + mouth * 0.15, 0, 1) * face
    return face * 0.5


def _build_cell(
    portrait_bgr: np.ndarray,
    cell_idx: int,
    cartoon_idle_gray: np.ndarray | None = None,
    cartoon_pose_gray: np.ndarray | None = None,
) -> np.ndarray:
    if cell_idx == 0:
        return portrait_bgr.copy()
    h, w = portrait_bgr.shape[:2]

    if cell_idx == 5:
        flow = _blink_flow(h, w)
    else:
        flow = _parametric_flow(h, w, cell_idx)
        # Cartoon guide only for mouth visemes / celebrate — listen/think
        # full-face flow still melted cheeks on photoreal portraits.
        use_guide = (
            cartoon_idle_gray is not None
            and cartoon_pose_gray is not None
            and cell_idx in (1, 2, 3, 4, 8)
        )
        if use_guide:
            guide = _optical_flow(cartoon_idle_gray, cartoon_pose_gray)
            mag = np.linalg.norm(guide, axis=2)
            guide[mag > h * 0.07] = 0
            region = _region_mask(h, w, cell_idx)[..., None]
            flow = flow + guide * region * 0.7

    flow[..., 0] = cv2.GaussianBlur(flow[..., 0], (0, 0), 1.6)
    flow[..., 1] = cv2.GaussianBlur(flow[..., 1], (0, 0), 1.6)
    warped = _remap(portrait_bgr, flow)
    blend = {
        1: 0.90,
        2: 0.93,
        3: 0.91,
        4: 0.92,
        5: 0.95,
        6: 0.82,
        7: 0.80,
        8: 0.90,
    }.get(cell_idx, 0.88)
    return _blend(portrait_bgr, warped, blend)


def _load_optional_frame(
    frames_dir: Path | None, persona: str, idx: int, side: int
) -> np.ndarray | None:
    if frames_dir is None:
        return None
    for name in (f"{idx:02d}.png", f"{CELL_LABELS[idx]}.png", f"{idx}.png"):
        path = frames_dir / persona / name
        if path.is_file():
            return _resize_square(_imread_rgba(path), side)
    return None


def _split_atlas(rgba: np.ndarray, cols: int = 3, rows: int = 3) -> list[np.ndarray]:
    h, w = rgba.shape[:2]
    cw, ch = w // cols, h // rows
    cells: list[np.ndarray] = []
    for r in range(rows):
        for c in range(cols):
            cells.append(rgba[r * ch : (r + 1) * ch, c * cw : (c + 1) * cw].copy())
    return cells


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
    idle_gray: np.ndarray | None = None
    if cartoon_path.is_file():
        cartoon = _imread_rgba(cartoon_path)
        cartoon_cells = [_resize_square(c, cell_side) for c in _split_atlas(cartoon)]
        idle_gray = cv2.cvtColor(_to_bgr(cartoon_cells[0]), cv2.COLOR_BGR2GRAY)

    cells_rgba: list[np.ndarray] = []
    for idx in range(9):
        framed = _load_optional_frame(frames_dir, persona, idx, cell_side)
        if framed is not None:
            cells_rgba.append(framed)
            continue
        pose_gray = None
        if cartoon_cells is not None and idle_gray is not None and idx < len(cartoon_cells):
            pose_gray = cv2.cvtColor(_to_bgr(cartoon_cells[idx]), cv2.COLOR_BGR2GRAY)
        bgr = _build_cell(portrait_bgr, idx, idle_gray, pose_gray)
        cells_rgba.append(_to_rgba(bgr, alpha))

    atlas = np.zeros((cell_side * 3, cell_side * 3, 4), dtype=np.uint8)
    for i, cell in enumerate(cells_rgba):
        r, c = divmod(i, 3)
        atlas[
            r * cell_side : (r + 1) * cell_side,
            c * cell_side : (c + 1) * cell_side,
        ] = cell
    return atlas


def save_webp(rgba: np.ndarray, path: Path, quality: int = 90) -> None:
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
    ap.add_argument("--quality", type=int, default=90)
    args = ap.parse_args()

    ids = tuple(args.only) if args.only else PERSONA_IDS
    also_harmony = args.also_harmony and not args.no_harmony
    if os.environ.get("AE_LIVE_ATLAS_CUDA") == "1":
        print("AE_LIVE_ATLAS_CUDA=1 noted (parametric path is CPU).")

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
