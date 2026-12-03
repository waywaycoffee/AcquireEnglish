#!/usr/bin/env python3
"""把重新生成的表情格对齐回中性帧，消除逐格生成带来的姿势漂移。

对每个 (角色, 表情, 口型) 格子：
1. 按背景色求人像包围盒，等比缩放到 720 画布（与 build_face_assets 一致）；
2. 用 ECC 相似变换把轮廓对齐到该角色的 face_neutral_mouth0；
3. 背景抠像合成回 #EDE9E4，并按中性帧颊部亮度做局部曝光对齐；
4. 写回 face_<expr>_mouth<n>.webp。

随后用新格子重建 blink_<expr>.webp（把 blink_neutral 的眼部横带羽化移植过来）。

用法：
  python repose_env_cells.py <assets_root> --char emma --src <生成图目录>
生成图命名：<expr>_<mouth>.jpg|png，expr ∈ think/expect/demo/empathy，mouth ∈ 0/1/2。
"""
from __future__ import annotations

import argparse
import os
import sys

import cv2
import numpy as np
from PIL import Image

S = 720
BG = (237, 233, 230)
TOL = 26
EXPRS = ["think", "expect", "demo", "empathy"]


def bg_diff_mask(rgb, tol=TOL):
    d = np.abs(rgb.astype(np.float32) - np.array(BG, np.float32)).max(axis=2)
    m = (d > tol).astype(np.uint8)
    m = cv2.morphologyEx(m, cv2.MORPH_OPEN, np.ones((3, 3), np.uint8))
    n, lab, stats, _ = cv2.connectedComponentsWithStats(m, 8)
    if n <= 1:
        return m
    idx = 1 + int(np.argmax(stats[1:, cv2.CC_STAT_AREA]))
    keep = (lab == idx).astype(np.uint8)
    x, y, w, h = stats[idx, :4]
    keep[y:y + h, x:x + w] = cv2.morphologyEx(
        keep[y:y + h, x:x + w], cv2.MORPH_CLOSE, np.ones((9, 9), np.uint8))
    return keep


def fit_canvas(rgb):
    m = bg_diff_mask(rgb)
    ys, xs = np.where(m > 0)
    if len(xs) < 100:
        return None, None
    x0, x1, y0, y1 = xs.min(), xs.max() + 1, ys.min(), ys.max() + 1
    w, h = x1 - x0, y1 - y0
    side = int(max(w, h) / 0.92)
    out = np.full((side, side, 3), BG, np.float32)
    ox, oy = (side - w) // 2, (side - h) // 2
    out[oy:oy + h, ox:ox + w] = rgb[y0:y1, x0:x1]
    mo = np.zeros((side, side), np.float32)
    mo[oy:oy + h, ox:ox + w] = m[y0:y1, x0:x1]
    return (cv2.resize(out, (S, S), interpolation=cv2.INTER_AREA),
            (cv2.resize(mo, (S, S), interpolation=cv2.INTER_AREA) > 0.5).astype(np.float32))


_DETECTOR = None


def face_eyes(rgb, model):
    """YuNet 检测双眼中心，作为尺度/位置/倾斜的唯一锚点。"""
    global _DETECTOR
    if _DETECTOR is None:
        _DETECTOR = cv2.FaceDetectorYN_create(model, "", (S, S), 0.6, 0.3, 5000)
    bgr = cv2.cvtColor(rgb.astype(np.uint8), cv2.COLOR_RGB2BGR)
    n, faces = _DETECTOR.detect(bgr)
    if faces is None or len(faces) == 0:
        return None
    f = max(faces, key=lambda r: r[2] * r[3])
    return np.float32([[f[4], f[5]], [f[6], f[7]]])   # 右眼、左眼


def similarity(src_pts, dst_pts):
    M, _ = cv2.estimateAffinePartial2D(src_pts, dst_pts, method=cv2.LMEDS)
    return M


def warp_with(rgb, mask, M):
    moved = cv2.warpAffine(rgb, M, (S, S), flags=cv2.INTER_LINEAR,
                           borderMode=cv2.BORDER_REPLICATE)
    mm = cv2.warpAffine(mask, M, (S, S), flags=cv2.INTER_NEAREST, borderValue=0)
    return moved, (mm > 0.5).astype(np.float32)


def patch_lum(im):
    g = 0.299 * im[..., 0] + 0.587 * im[..., 1] + 0.114 * im[..., 2]
    yy, xx = np.mgrid[0:S, 0:S]
    p = ((xx - S // 2) ** 2 + (yy - int(0.47 * S)) ** 2) < (int(0.10 * S)) ** 2
    return float(g[p].mean())


def harmonize(im, ref_lum):
    hm = np.zeros((S, S), np.float32)
    cv2.ellipse(hm, (S // 2, int(0.44 * S)), (int(0.25 * S), int(0.30 * S)), 0, 0, 360, 1, -1)
    hm = cv2.GaussianBlur(hm, (0, 0), 16)
    cur = im.copy()
    for _ in range(4):
        lum = patch_lum(cur)
        if abs(lum - ref_lum) < 0.5:
            break
        gain = float(np.clip(ref_lum / max(lum, 1.0), 0.88, 1.16))
        cur = im * (1 - hm[..., None]) + im * gain * hm[..., None]
    return np.clip(cur, 0, 255)


def compose(fg, mask):
    a = cv2.GaussianBlur(mask, (0, 0), 1.2)[..., None]
    bg = np.full_like(fg, BG, np.float32)
    return np.clip(fg * a + bg * (1 - a), 0, 255)


def eye_band(ref_eyes):
    """用中性帧的双眼位置定眼部横带（眨眼只改这一条）。"""
    y = float(ref_eyes[:, 1].mean())
    y0 = int(max(0, y - 0.055 * S))
    y1 = int(min(S, y + 0.065 * S))
    return y0, y1


def write_blink(assets, char, expr, band, ref_eyes=None, mode="band", yunet=None):
    src = os.path.join(assets, char, f"face_{expr}_mouth0.webp")
    blink_src = os.path.join(assets, char, "blink_neutral.webp")
    neutral_src = os.path.join(assets, char, "face_neutral_mouth0.webp")
    dst = os.path.join(assets, char, f"blink_{expr}.webp")
    if band is None:
        Image.open(blink_src).save(dst, "WEBP", quality=90, method=6)
        return False
    # 原始 blink_neutral 是九宫格切图，人物尺度/位置与当前中性帧不一致，
    # 先用双眼锚点把它对齐到中性帧，否则移植/差分都会留下错位环。
    blk = np.asarray(Image.open(blink_src).convert("RGB"), np.float32)
    if blk.shape[0] != S or blk.shape[1] != S:
        blk = cv2.resize(blk, (S, S), interpolation=cv2.INTER_AREA)
    if yunet is not None and ref_eyes is not None:
        be = face_eyes(blk, yunet)
        if be is not None:
            blk = cv2.warpAffine(blk, similarity(be, ref_eyes), (S, S),
                                 flags=cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE)
    if mode == "diff":
        base = np.asarray(Image.open(src).convert("RGB"), np.float32).copy()
        neu = np.asarray(Image.open(neutral_src).convert("RGB"), np.float32)
        delta = blk - neu
        # 只保留眼睑/睫毛这一层的明暗变化，压掉两版图之间大面积的皮肤亮度差
        delta = np.clip(delta, -46, 46)
        cx = float(ref_eyes[:, 0].mean())
        cy = float(ref_eyes[:, 1].mean())
        yy, xx = np.mgrid[0:S, 0:S]
        m = (((xx - cx) / (0.155 * S)) ** 2 + ((yy - cy) / (0.058 * S)) ** 2) < 1.0
        m = cv2.GaussianBlur(m.astype(np.float32), (0, 0), 0.014 * S)[..., None]
        out = base + delta * m
        Image.fromarray(np.clip(out, 0, 255).astype(np.uint8)).save(
            dst, "WEBP", quality=90, method=6)
        return True
    base = np.asarray(Image.open(src).convert("RGB"), np.float32).copy()
    eyes = blk
    # 用中心在双眼、边缘柔和过渡的椭圆遮罩贴闭眼区域：
    # 整条矩形带的上下边会因两版图几何差留下台阶，椭圆羽化后过渡不可见。
    cx = float(S // 2) if ref_eyes is None else float(ref_eyes[:, 0].mean())
    cy = float(S // 2) if ref_eyes is None else float(ref_eyes[:, 1].mean())
    yy, xx = np.mgrid[0:S, 0:S]
    m = (((xx - cx) / (0.215 * S)) ** 2 + ((yy - cy) / (0.055 * S)) ** 2) < 1.0
    m = cv2.GaussianBlur(m.astype(np.float32), (0, 0), 0.020 * S)[..., None]
    base = base * (1 - m) + eyes * m
    Image.fromarray(np.clip(base, 0, 255).astype(np.uint8)).save(dst, "WEBP", quality=90, method=6)
    return True


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("assets_root")
    ap.add_argument("--char", required=True)
    ap.add_argument("--src", default="")
    ap.add_argument("--exprs", default=",".join(EXPRS))
    ap.add_argument("--skip-blink", action="store_true")
    ap.add_argument("--skip-mid", action="store_true")
    ap.add_argument("--blink-only", action="store_true",
                    help="只按现有 face_* 重做 blink_*，不重跑对齐")
    ap.add_argument("--mask-clamp", type=int, default=0,
                    help="把新帧掩膜限制在中性帧掩膜膨胀 N 像素内，去掉生成图自带的背景晕色/色块")
    ap.add_argument("--blink-mode", default="band", choices=("band", "diff"),
                    help="band=移植中性眨眼帧眼部横带；diff=只传递闭眼差异层")
    ap.add_argument("--yunet", default=os.path.join(os.path.dirname(os.path.dirname(
        os.path.abspath(__file__))), "models", "face_detection_yunet_2023mar.onnx"))
    args = ap.parse_args()

    assets = args.assets_root
    char = args.char
    ref = np.asarray(Image.open(os.path.join(assets, char, "face_neutral_mouth0.webp"))
                     .convert("RGB"), np.float32)
    ref_mask = bg_diff_mask(ref)
    ref_lum = patch_lum(ref)
    ref_eyes = face_eyes(ref, args.yunet)
    if ref_eyes is None:
        print(f"FAIL {char}: no face in neutral")
        return 1
    rys, rxs = np.where(ref_mask > 0)

    rows = []
    if args.mask_clamp > 0:
        c = args.mask_clamp
        allowed = cv2.dilate(ref_mask, np.ones((2 * c + 1, 2 * c + 1), np.uint8))
    else:
        allowed = None
    src_dir = args.src or ""
    for expr in args.exprs.split(","):
        for mouth in range(3):
            if args.blink_only:
                continue
            cand = None
            for ext in (".png", ".jpg", ".jpeg", ".webp"):
                p = os.path.join(src_dir, f"{expr}_{mouth}{ext}")
                if os.path.exists(p):
                    cand = p
                    break
            if cand is None:
                print(f"MISS {char}/{expr}/{mouth}")
                continue
            rgb = np.asarray(Image.open(cand).convert("RGB"), np.float32)
            if rgb.shape[0] != S or rgb.shape[1] != S:
                rgb = cv2.resize(rgb, (S, S), interpolation=cv2.INTER_AREA)
            fitted, gmask = fit_canvas(rgb)
            if fitted is None:
                print(f"FAIL {char}/{expr}/{mouth} no subject")
                continue
            eyes = face_eyes(fitted, args.yunet)
            if eyes is None:
                print(f"FACE-MISS {char}/{expr}/{mouth} 保持原样")
                continue
            M = similarity(eyes, ref_eyes)
            moved, mmask = warp_with(fitted, gmask, M)
            if allowed is not None:
                mmask = (mmask * allowed).astype(np.float32)
            # 量化对齐残差：对齐后双眼间距/中点/倾角与参考的差
            e2 = cv2.transform(eyes.reshape(1, -1, 2), M).reshape(-1, 2)
            d_mid = float(np.linalg.norm(e2.mean(axis=0) - ref_eyes.mean(axis=0)))
            d_span = float(abs(np.linalg.norm(e2[1] - e2[0]) - np.linalg.norm(ref_eyes[1] - ref_eyes[0])))
            ang = float(abs(np.degrees(np.arctan2(*(e2[1] - e2[0])[::-1]))
                            - np.degrees(np.arctan2(*(ref_eyes[1] - ref_eyes[0])[::-1]))))
            out = harmonize(compose(moved, mmask), ref_lum)
            dst = os.path.join(assets, char, f"face_{expr}_mouth{mouth}.webp")
            Image.fromarray(out.astype(np.uint8)).save(dst, "WEBP", quality=90, method=6)

            inter = np.logical_and(mmask > 0.5, ref_mask > 0.5).sum()
            union = np.logical_or(mmask > 0.5, ref_mask > 0.5).sum()
            ys, xs = np.where(mmask > 0.5)
            rows.append((f"{expr}/{mouth}", d_mid, d_span, ang, inter / union,
                         xs.mean() - rxs.mean(), ys.mean() - rys.mean()))

    if not args.skip_blink:
        band = eye_band(ref_eyes)
        for expr in args.exprs.split(","):
            ok = write_blink(assets, char, expr, band, ref_eyes, mode=args.blink_mode,
                             yunet=args.yunet)
            print(f"blink {char}/{expr} {'band' if ok else 'COPY'}")
        print(f"eye band y={band[0]}..{band[1]}")

    for name, d_mid, d_span, ang, iou, dx, dy in rows:
        print(f"  {name:12s} mid={d_mid:.1f}px span={d_span:.1f}px tilt={ang:.1f}° "
              f"iou={iou:.4f} dcx={dx:+.1f} dcy={dy:+.1f}")

    if not args.skip_mid:
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
        import subprocess
        cmd = [sys.executable, os.path.join(os.path.dirname(os.path.abspath(__file__)),
                                           "build_transition_frames.py"),
               assets, "--chars", char, "--overwrite"]
        r = subprocess.run(cmd, capture_output=True, text=True)
        print((r.stdout or "").strip()[-600:])
        if r.returncode != 0:
            print("MID FAILED", (r.stderr or "")[-400:])
    return 0


if __name__ == "__main__":
    sys.exit(main())
