"""把已切好的表情帧统一底色（神经网络抠像 + 纯色底合成）。

为什么需要：AI 生成的 mouth0/1/2 三张九宫格，每格背景色并不完全一致；说话时
0→1→2 高频切档，100ms 淡入里就能看到底色跳动。简单的色阶校正/刷边都解决不了
（格内自带渐变、头发遮挡留下残色），只能把人物抠出来贴到同一个底色上。

管线（rembg u2net_human_seg）：
1. 逐帧求人物 alpha；
2. alpha 腐蚀 2 次（3px）再去掉边缘一两像素的原背景残色（"halo"），再轻微模糊做抗锯齿；
3. 目标底色取该角色所有帧边框环的中位色（不取单帧，避免取到画面里的装饰色块）；
4. 合成写回 webp，manifest 记 `bg`。

依赖：rembg(onnxruntime)、opencv-python-headless、numpy、Pillow。首次运行会下载
u2net_human_seg 模型（约 176MB，缓存在 ~/.rembg/models）。

用法：
    python matte_assets.py <assets_root> [char ...] [--only-blink]
"""
import json
import os
import sys

import cv2
import numpy as np
from PIL import Image
from rembg import new_session, remove

SESSION = new_session("u2net_human_seg")
FIXED_TARGET = (237, 233, 228)   # 全角色统一影棚底（浅暖灰）
ERODE_PX = 3          # 边缘内收像素，用于吃掉原背景在头发边缘的反光



def top_color(bgr):
    """取四角小方块的中位色作为该帧背景色。

    人像居中，四角一定是背景；上沿整行会被个别放大构图里的头发污染，
    所以不用整行。
    """
    h, w = bgr.shape[:2]
    s = max(3, min(h, w) // 60)
    corners = np.concatenate([bgr[:s, :s].reshape(-1, 3), bgr[:s, -s:].reshape(-1, 3),
                              bgr[-s:, :s].reshape(-1, 3), bgr[-s:, -s:].reshape(-1, 3)])
    return np.median(corners, axis=0)


def char_target(char_dir):
    """整角色统一底色。

    九宫格生成时每格背景色并不一致（实测同一张图里能同时出现 233 粉、150 灰），
    取任何"原色"都会得到脏色，所以统一给一个固定影棚底，16 个角色共用，
    列表页与说话切档时都不会跳色。
    """
    cols = []
    for f in sorted(os.listdir(char_dir)):
        if f.endswith(".webp") and (f.startswith("face_") or f.startswith("blink_")):
            bgr = cv2.cvtColor(np.array(Image.open(os.path.join(char_dir, f)).convert("RGB")), cv2.COLOR_RGB2BGR)
            cols.append(top_color(bgr))
    med = np.median(np.array(cols), axis=0)
    if FIXED_TARGET:
        return FIXED_TARGET
    return int(med[2]), int(med[1]), int(med[0])


def cutout(path, target):
    im = Image.open(path).convert("RGB")
    rgba = remove(im, session=SESSION)
    a = np.array(rgba.split()[3])
    k = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (ERODE_PX * 2 + 1,) * 2)
    a = cv2.erode(a, k, iterations=2)
    a = cv2.GaussianBlur(a, (3, 3), 0)
    body = np.array(rgba)
    body[:, :, 3] = a
    fg = Image.fromarray(body)
    out = Image.new("RGB", im.size, target)
    out.paste(fg, (0, 0), fg.split()[3])
    out.save(path, "WEBP", quality=88, method=6)


def process_char(char_dir, only_blink=False):
    files = [f for f in sorted(os.listdir(char_dir)) if f.endswith(".webp")]
    if only_blink:
        files = [f for f in files if f.startswith("blink_")]
    else:
        files = [f for f in files if f.startswith("face_") or f.startswith("blink_")]
    if not files:
        return None
    target = char_target(char_dir)
    for f in files:
        cutout(os.path.join(char_dir, f), target)
    mp = os.path.join(char_dir, "manifest.json")
    if os.path.exists(mp):
        m = json.load(open(mp, encoding="utf-8"))
        m["bg"] = list(target)
        json.dump(m, open(mp, "w", encoding="utf-8"), ensure_ascii=False, indent=2)
    return target


def main():
    args = sys.argv[1:]
    only_blink = "--only-blink" in args
    args = [a for a in args if a != "--only-blink"]
    root = args[0]
    chars = args[1:] or sorted(d for d in os.listdir(root)
                               if os.path.isdir(os.path.join(root, d)))
    for c in chars:
        t = process_char(os.path.join(root, c), only_blink)
        print(f"{c}: bg={t}" if t else f"{c}: skip", flush=True)


if __name__ == "__main__":
    main()
