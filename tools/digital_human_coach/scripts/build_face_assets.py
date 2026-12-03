"""把 3×3 表情九宫格切成网格法资产，并对齐尺寸与构图。

输入：一张 3×3 九宫格（live 写实版），每格一个人像。
输出：24 个 face_<expr>_mouth<lv>.webp + manifest.json + 一条呼吸微动 GIF。

用法：
    python build_face_assets.py <char> <grid_mouth0> <grid_mouth1> <grid_mouth2> [outdir]

对齐做法：以背景色为参照求人物包围盒，按包围盒等比裁切并贴到固定画布，
这样即使生成图里各格人像大小不一，切出来的 24 张也能互切不跳。
"""
import json
import os
import sys

from PIL import Image, ImageChops, ImageDraw, ImageFilter

EXPRS = ["neutral", "praise", "correct", "think", "expect", "demo", "aha", "empathy"]
CANVAS = 720          # 交付画布边长
HEAD_RATIO = 0.92     # 人物包围盒占画布的比例，留 4% 边距
BG_TOL = 26           # 背景判定阈值


def bg_color(cell):
    px = cell.convert("RGB")
    w, h = px.size
    corners = [px.getpixel((2, 2)), px.getpixel((w - 3, 2)),
               px.getpixel((2, h - 3)), px.getpixel((w - 3, h - 3))]
    return tuple(sum(c[i] for c in corners) // 4 for i in range(3))


def person_bbox(cell):
    rgb = cell.convert("RGB")
    bg = Image.new("RGB", rgb.size, bg_color(cell))
    diff = ImageChops.difference(rgb, bg).convert("L").point(lambda v: 255 if v > BG_TOL else 0)
    box = diff.getbbox()
    return box or (0, 0, rgb.size[0], rgb.size[1])


def normalize(cell, canvas=CANVAS):
    box = person_bbox(cell)
    crop = cell.crop(box)
    w, h = crop.size
    side = int(max(w, h) / HEAD_RATIO)
    out = Image.new("RGB", (side, side), bg_color(cell))
    out.paste(crop, ((side - w) // 2, (side - h) // 2))
    return out.resize((canvas, canvas), Image.LANCZOS)


def split_grid(path, cols=3, rows=3):
    im = Image.open(path).convert("RGB")
    w, h = im.size
    cw, ch = w // cols, h // rows
    cells = []
    for r in range(rows):
        for c in range(cols):
            inset = max(3, cw // 100)   # 切掉格间白色分隔线，避免它被算进人物包围盒
            cells.append(im.crop((c * cw + inset, r * ch + inset,
                                  (c + 1) * cw - inset, (r + 1) * ch - inset)))
    return cells



BAND = 46      # 外圈刷成统一背景色的宽度（像素，720 画布）
FEATHER = 28   # 向内羽化宽度


def frame_ring_mean(im, band=None):
    """只取画面上沿的一条横带作为背景色估计。

    下沿有肩膀和衣服，会污染估计，所以不用。
    """
    w, h = im.size
    band = band or max(8, h // 12)
    px = im.load()
    acc = [0, 0, 0]; n = 0
    for y in range(2, band, 2):
        for x in range(2, w - 2, 4):
            c = px[x, y]
            for i in range(3): acc[i] += c[i]
            n += 1
    return tuple(v / max(1, n) for v in acc)


def bg_mask(im, tol=30, feather=2):
    """求“背景掩膜”（255=背景）。颜色距离用本帧上沿横带均值做参考，
    只保留与画面边缘连通的那一块，因此人脸内部的浅色不会被误判成背景。"""
    w, h = im.size
    bg = tuple(int(round(v)) for v in frame_ring_mean(im))
    diff = ImageChops.difference(im, Image.new("RGB", (w, h), bg)).convert("L")
    mask = diff.point(lambda v: 255 if v <= tol else 0)

    seeds = [(x, 1) for x in range(2, w, 8)]
    seeds += [(1, y) for y in range(2, h, 8)] + [(w - 2, y) for y in range(2, h, 8)]
    seeds += [(x, h - 2) for x in range(2, w, 24)]
    for xy in seeds:
        if mask.getpixel(xy) == 255:
            ImageDraw.floodfill(mask, xy, 128)
    m = mask.point(lambda v: 255 if v == 128 else 0)
    if feather:
        m = m.filter(ImageFilter.GaussianBlur(feather))
    return m


def matte_bg(im, target, mask=None, tol=30):
    """用背景掩膜把底色换成统一目标色。

    mask 可复用同一角色的 neutral 帧结果（各帧头部位置已归一，几乎重合），
    这样三档底色绝对一致，连格内渐变/vignette 也一起被抹平。
    """
    target = tuple(int(round(v)) for v in target)
    m = mask if mask is not None else bg_mask(im, tol)
    out = Image.new("RGB", im.size, target)
    out.paste(im, (0, 0), Image.eval(m, lambda v: 255 - v))
    return out


def idle_gif(static_webp, out_gif, size=480, frames=4, scale=1.012, dur=460, colors=64):
    """静息微动：480px、64 色、轻微呼吸缩放。"""
    im = Image.open(static_webp).convert("RGB").resize((size, size), Image.LANCZOS)
    seq = []
    for i in range(frames):
        sc = 1.0 if i in (0, frames - 1) else scale
        box = (size * (1 - sc) / 2, size * (1 - sc) / 2, size * (1 + sc) / 2, size * (1 + sc) / 2)
        seq.append(im.resize(im.size, Image.LANCZOS).crop(tuple(int(v) for v in box)).resize((size, size), Image.LANCZOS))
    seq = [f.quantize(colors=colors, method=Image.MEDIANCUT) for f in seq]
    seq[0].save(out_gif, save_all=True, append_images=seq[1:],
                duration=dur, loop=0, optimize=True, disposal=2)


def refresh_manifest(outdir):
    """按实际文件刷新 manifest 的 idle_gif / blink 字段。"""
    mp = os.path.join(outdir, "manifest.json")
    m = json.load(open(mp, encoding="utf-8"))
    for expr, row in m["expressions"].items():
        row["idle_gif"] = f"idle_{expr}.gif" if os.path.exists(os.path.join(outdir, f"idle_{expr}.gif")) else None
        row["blink"] = f"blink_{expr}.webp" if os.path.exists(os.path.join(outdir, f"blink_{expr}.webp")) else None
    m["note"] = "idle GIF 仅 neutral 一条（480px/64色/呼吸微动）；blink 为独立眨眼静帧，可叠加在任意表情上。"
    json.dump(m, open(mp, "w", encoding="utf-8"), ensure_ascii=False, indent=2)


def build(char, grids, outdir):
    """切 3 张九宫格 → 24 张 face_<expr>_mouth<lv>.webp + manifest。"""
    os.makedirs(outdir, exist_ok=True)
    manifest = {"char": char, "canvas": CANVAS, "expressions": {}, "mouth_levels": [0, 1, 2]}
    for lv, grid in enumerate(grids):
        cells = split_grid(grid)
        for i, expr in enumerate(EXPRS):
            img = normalize(cells[i])
            name = f"face_{expr}_mouth{lv}.webp"
            img.save(os.path.join(outdir, name), "WEBP", quality=88, method=6)
            manifest["expressions"].setdefault(expr, {})[f"mouth{lv}"] = name
    with open(os.path.join(outdir, "manifest.json"), "w", encoding="utf-8") as f:
        json.dump(manifest, f, ensure_ascii=False, indent=2)
    return manifest


def build_blink(char, grid_path, outdir, target=None):
    """把眨眼九宫格切成 8 张 blink_<expr>.webp（只对齐构图，不做底色处理）。

    底色统一交给 matte_assets.py 的 GrabCut 流程，与 24 张主表情走同一条管线，
    否则眨眼帧与主帧会有底色差。
    """
    cells = split_grid(grid_path)
    for i, expr in enumerate(EXPRS):
        img = normalize(cells[i])
        img.save(os.path.join(outdir, f"blink_{expr}.webp"), "WEBP", quality=88, method=6)
    refresh_manifest(outdir)
    return EXPRS


def build_one(char, grid_paths, outdir, only_neutral_idle=True, unify_background=False):
    manifest = build(char, grid_paths, outdir)
    # 背景归一为可选：默认关闭。开启后会把最外圈刷成统一色，
    # 但不同格的底色差异仍会在人像边缘内残留一圈色差，实测收益有限。
    if unify_background:
        ref = Image.open(os.path.join(outdir, "face_neutral_mouth0.webp")).convert("RGB")
        target = frame_ring_mean(ref)
        for lv in range(3):
            for e in EXPRS:
                fp = os.path.join(outdir, f"face_{e}_mouth{lv}.webp")
                matte_bg(Image.open(fp).convert("RGB"), target, tol=42).save(fp, "WEBP", quality=88, method=6)
        for e in EXPRS:
            bp = os.path.join(outdir, f"blink_{e}.webp")
            if os.path.exists(bp):
                matte_bg(Image.open(bp).convert("RGB"), target, tol=42).save(bp, "WEBP", quality=88, method=6)
    idle_gif(os.path.join(outdir, "face_neutral_mouth0.webp"), os.path.join(outdir, "idle_neutral.gif"))
    if not only_neutral_idle:
        for e in EXPRS:
            if e != "neutral":
                idle_gif(os.path.join(outdir, f"face_{e}_mouth0.webp"), os.path.join(outdir, f"idle_{e}.gif"))
    else:
        for e in EXPRS:
            if e != "neutral":
                path = os.path.join(outdir, f"idle_{e}.gif")
                if os.path.exists(path):
                    os.remove(path)
    refresh_manifest(outdir)
    return char


if __name__ == "__main__":
    if len(sys.argv) < 2:
        print(__doc__)
        sys.exit(1)

    if sys.argv[1] == "--batch":
        # 用法：--batch chars.txt grids_dir assets_root
        chars_file, grids_dir = sys.argv[2], sys.argv[3]
        assets_root = sys.argv[4] if len(sys.argv) > 4 else "assets"
        chars = [l.split()[0] for l in open(chars_file, encoding="utf-8") if l.strip()]
        failed = []
        for c in chars:
            try:
                build_one(c, [os.path.join(grids_dir, f"{c}_{i}.png") for i in range(3)],
                          os.path.join(assets_root, c))
                print(f"ok  {c}")
            except Exception as ex:
                failed.append((c, str(ex))); print(f"fail {c}: {ex}")
        print(f"batch done: {len(chars) - len(failed)}/{len(chars)}", failed)
        sys.exit(0)

    char = sys.argv[1]
    grids = sys.argv[2:5]
    outdir = sys.argv[5] if len(sys.argv) > 5 else os.path.join("assets", char)
    build_one(char, grids, outdir)
    print(f"done: {outdir}  24 张 + manifest + idle_neutral.gif")
