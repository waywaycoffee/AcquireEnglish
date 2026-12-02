#!/usr/bin/env python3
"""Companion course / 互动识词课 — Pencil confirm using USER fig2 background.

CRITICAL: Do NOT redraw night-sky / trees / animals / clouds.
Use the user's fig2 JPG as the background asset unchanged (cover-fit).
Only overlay UI chrome; mask burned-in 「AI生成」 watermarks.
Keep Acquire English / 爱快英语 as logo overlays.

Background (canonical copy for mocks):
  exports/photo-tutor-course/bg_night_sky_user.jpg

Frames (390×844):
  00 styleboard — bg + tokens note
  01 lobby
  02 teach     — mostly user's fig2 (watermark cleared) + collect ★
  03 score
  04 celebrate

Awaiting visual confirmation — do NOT Flutter-skin until approved.
"""
from __future__ import annotations

import json
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent
PEN_PATH = ROOT / "photo_tutor_course.pen"
EXPORT = ROOT / "exports" / "photo-tutor-course"
USER_BG = EXPORT / "bg_night_sky_user.jpg"
# Fallback path if copy missing (Cursor assets).
USER_BG_SRC = Path(
    "/Users/way/.cursor/projects/Users-way-acquireEnglish/assets/"
    "__2026-12-02_16.51.05-8659fbc8-86ea-4414-af29-d37cf7e2925a.jpg"
)
ASSETS = ROOT.parent / "assets" / "img"
LOGO_AE = ASSETS / "logo_ae.png"

W, H = 390, 844

# UI chrome tokens (overlay only — not painting the scenic base)
CARD = "#14203A"
CARD_GLOW = "#4AA8FF"
LIME = "#B8F24A"
CYAN = "#5EE7FF"
STAR = "#FFE566"
TEXT = "#F7F4FF"
MUTED = "#B8B0D0"
PILL = "#243048"
MINT_BTN = "#8EF06A"
CORAL = "#FF8A7A"
GOLD = "#FFC857"
LAVENDER = "#C4A8FF"


def hex_rgb(h: str) -> tuple[int, int, int]:
    h = h.lstrip("#")
    if len(h) == 8:
        h = h[:6]
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16))


def hex_rgba(h: str, a: int = 255) -> tuple[int, int, int, int]:
    r, g, b = hex_rgb(h)
    return (r, g, b, a)


def font(size: int, bold: bool = False) -> ImageFont.ImageFont:
    candidates = (
        "/System/Library/Fonts/STHeiti Medium.ttc" if bold else "/System/Library/Fonts/STHeiti Light.ttc",
        "/System/Library/Fonts/Hiragino Sans GB.ttc",
        "/System/Library/Fonts/Supplemental/Arial Unicode.ttf",
        "/Library/Fonts/Arial Unicode.ttf",
    )
    for path in candidates:
        try:
            return ImageFont.truetype(path, size, index=0)
        except OSError:
            continue
    return ImageFont.load_default()


def rr(draw: ImageDraw.ImageDraw, box, r, fill, outline=None, width=1):
    fill_c = hex_rgb(fill) if isinstance(fill, str) else fill
    out_c = hex_rgb(outline) if outline else None
    draw.rounded_rectangle(box, radius=r, fill=fill_c, outline=out_c, width=width)


def txt(draw, xy, s, f, fill, anchor=None):
    draw.text(
        xy,
        s,
        font=f,
        fill=hex_rgb(fill) if isinstance(fill, str) else fill,
        anchor=anchor,
    )


def draw_star(draw, cx, cy, r=5, fill=STAR, points=5):
    import math

    coords = []
    for i in range(points * 2):
        ang = -math.pi / 2 + i * math.pi / points
        rad = r if i % 2 == 0 else r * 0.42
        coords.append((cx + rad * math.cos(ang), cy + rad * math.sin(ang)))
    draw.polygon(coords, fill=hex_rgb(fill))


def ensure_user_bg() -> Path:
    if USER_BG.exists():
        return USER_BG
    if USER_BG_SRC.exists():
        EXPORT.mkdir(parents=True, exist_ok=True)
        Image.open(USER_BG_SRC).convert("RGB").save(USER_BG, quality=95)
        return USER_BG
    raise FileNotFoundError(f"User fig2 background missing: {USER_BG}")


def load_user_bg() -> Image.Image:
    """Cover-fit user's fig2 into 390×844 — no scene redraw."""
    src = Image.open(ensure_user_bg()).convert("RGB")
    sw, sh = src.size
    scale = max(W / sw, H / sh)
    nw, nh = int(sw * scale + 0.5), int(sh * scale + 0.5)
    resized = src.resize((nw, nh), Image.Resampling.LANCZOS)
    left = (nw - W) // 2
    top = (nh - H) // 2
    return resized.crop((left, top, left + W, top + H))


def mask_ai_watermark(img: Image.Image) -> Image.Image:
    """Cover burned-in 「AI生成」 with nearby sky pixels — no scene redraw."""
    out = img.copy()
    # Top-left corner where the watermark sits on fig2.
    patch = out.crop((24, 8, 72, 28)).resize((88, 28), Image.Resampling.BILINEAR)
    out.paste(patch, (2, 2))
    # Soft blend so the patch edge is less obvious.
    blur = out.crop((0, 0, 96, 36)).filter(ImageFilter.GaussianBlur(1.2))
    out.paste(blur, (0, 0))
    # Second pass: solid-ish sky sample from a clean nearby region.
    sample = out.getpixel((48, 40))
    d = ImageDraw.Draw(out)
    d.rectangle((0, 0, 78, 26), fill=sample)
    return out


def paste_logo_overlay(img: Image.Image, xy=(12, 36), size=32) -> Image.Image:
    """Keep Acquire English / 爱快英语 as UI overlays (may cover fig2 AQ)."""
    base = img.convert("RGBA")
    if LOGO_AE.exists():
        mark = Image.open(LOGO_AE).convert("RGBA").resize((size, size), Image.Resampling.LANCZOS)
        # Soft plate so logo reads on busy sky without redrawing scenery.
        plate = Image.new("RGBA", (size + 118, size + 8), (0, 0, 0, 0))
        pd = ImageDraw.Draw(plate)
        pd.rounded_rectangle((0, 0, size + 114, size + 6), radius=10, fill=(20, 12, 48, 140))
        base.alpha_composite(plate, dest=(xy[0] - 4, xy[1] - 2))
        base.alpha_composite(mark, dest=xy)
    d = ImageDraw.Draw(base)
    txt(d, (xy[0] + size + 6, xy[1] + 2), "Acquire English", font(10, True), TEXT)
    txt(d, (xy[0] + size + 6, xy[1] + 16), "爱快英语", font(9), MUTED)
    return base.convert("RGB")


def soft_panel(img: Image.Image, box, radius=22, fill=CARD, outline=CARD_GLOW, alpha=220) -> Image.Image:
    """Semi-opaque UI panel over user bg (covers burned-in teach card when needed)."""
    x0, y0, x1, y1 = box
    layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    r, g, b = hex_rgb(fill)
    d.rounded_rectangle((x0, y0, x1, y1), radius=radius, fill=(r, g, b, alpha))
    if outline:
        d.rounded_rectangle((x0, y0, x1, y1), radius=radius, outline=hex_rgb(outline), width=2)
    return Image.alpha_composite(img.convert("RGBA"), layer).convert("RGB")


def fav_star(draw, cx, cy, on=False):
    draw_star(draw, cx, cy, r=9, fill=GOLD if on else "#D0C8E8")


def sticker_chip(draw, x, y, label, *, fill=PILL, text_c=TEXT, pad_x=12, h=26, fsize=11, outline=CYAN):
    f = font(fsize, True)
    bbox = f.getbbox(label)
    tw = (bbox[2] - bbox[0]) if bbox else len(label) * 7
    w = tw + pad_x * 2
    rr(draw, (x, y, x + w, y + h), h // 2, fill, outline=outline, width=1)
    txt(draw, (x + w // 2, y + h // 2), label, f, text_c, anchor="mm")
    return w


def base_scene() -> Image.Image:
    img = load_user_bg()
    img = mask_ai_watermark(img)
    return img


# ───────────────────────── Frames ─────────────────────────


def frame_styleboard() -> Image.Image:
    img = base_scene()
    # Dim center so tokens read; keep sky/animals visible at edges.
    img = soft_panel(img, (16, 80, W - 16, 520), radius=24, fill="#1A1040", outline=LAVENDER, alpha=200)
    d = ImageDraw.Draw(img)
    img = paste_logo_overlay(img, (14, 40), 34)
    d = ImageDraw.Draw(img)
    txt(d, (W // 2, 110), "伴学课程 · 视觉系统", font(16, True), LIME, anchor="mm")
    txt(d, (W // 2, 134), "底图 = 用户 fig2（未重绘）", font(12, True), CYAN, anchor="mm")
    lines = [
        "· 夜空 / 云 / 树 / 猫狗 = 用户原图",
        "· 仅叠 UI 框、按钮、收藏 ★",
        "· 遮罩去掉 AI生成 水印",
        "· 保留 Acquire English / 爱快英语",
        "· 钩子精简：从这棵树说起",
    ]
    y = 170
    for line in lines:
        txt(d, (36, y), line, font(12), TEXT)
        y += 28
    swatches = [(LIME, "lime"), (CYAN, "cyan"), (GOLD, "star"), (MINT_BTN, "CTA")]
    x = 36
    for col, name in swatches:
        rr(d, (x, 340, x + 64, 388), 12, col)
        txt(d, (x + 32, 400), name, font(10), MUTED, anchor="mm")
        x += 80
    return img


def frame_lobby() -> Image.Image:
    img = base_scene()
    # Cover burned-in teach chrome; keep sky + footer animals.
    img = soft_panel(img, (14, 70, W - 14, 640), radius=26, fill="#160E38", outline=CARD_GLOW, alpha=210)
    d = ImageDraw.Draw(img)
    img = paste_logo_overlay(img, (14, 40), 32)
    d = ImageDraw.Draw(img)
    txt(d, (W // 2, 88), "互动识词课", font(18, True), TEXT, anchor="mm")
    rr(d, (W // 2 - 96, 108, W // 2 + 96, 128), 10, PILL)
    txt(d, (W // 2, 118), "认物 → 精讲 → 跟读", font(10, True), CYAN, anchor="mm")

    # Circular cut of teacher already in bg — draw ring cue only at upper center
    # without replacing the face art if still faintly visible under panel.
    d.ellipse((W // 2 - 54, 148, W // 2 + 54, 256), outline=hex_rgb(CYAN), width=3)
    txt(d, (W // 2, 268), "老师准备好了", font(11, True), MUTED, anchor="mm")

    rr(d, (28, 290, W - 28, 400), 18, CARD, CARD_GLOW, 2)
    txt(d, (44, 304), "照片里的词（点词收藏 ★）", font(12, True), CYAN)
    x = 40
    for lab, outline in (("tree ★", LIME), ("bush", CYAN), ("jeans", LAVENDER)):
        w = sticker_chip(d, x, 336, lab, pad_x=12, h=28, fsize=12, outline=outline)
        x += w + 8
    txt(d, (44, 376), "收藏进生词本 · 勾选后开课", font(11), MUTED)

    rr(d, (28, 418, W - 28, 500), 16, CARD, LAVENDER, 1)
    txt(d, (44, 434), "上课老师", font(12, True), TEXT)
    rr(d, (40, 458, 188, 486), 12, LAVENDER)
    txt(d, (114, 472), "中教 · 中英夹杂", font(11, True), "#1A1030", anchor="mm")
    rr(d, (200, 458, W - 40, 486), 12, PILL, MUTED, 1)
    txt(d, (270, 472), "纯外教", font(11, True), TEXT, anchor="mm")

    rr(d, (28, 520, W - 28, 586), 20, MINT_BTN)
    draw_star(d, W // 2 - 72, 553, r=8, fill="#FFF6C8")
    txt(d, (W // 2 + 6, 542), "开始互动课", font(16, True), "#102018", anchor="mm")
    txt(d, (W // 2, 566), "听讲 · 开口 · 得星", font(11), "#1A3A28", anchor="mm")
    txt(d, (W // 2, 612), "底图未改 · 仅叠开课 UI", font(10), MUTED, anchor="mm")
    return img


def frame_teach() -> Image.Image:
    """User fig2 IS the teach mock — clear watermark, keep logos, add collect ★."""
    img = base_scene()
    img = paste_logo_overlay(img, (10, 34), 30)
    d = ImageDraw.Draw(img)

    # Short hook already on fig2; reinforce progress if needed (light, non-destructive).
    # Cover any residual AI tag again after logo plate.
    sample = img.getpixel((40, 40))
    d.rectangle((0, 0, 70, 22), fill=sample)

    # Collect ★ on content card (top-right of burned-in card ~ y 300–520)
    fav_star(d, W - 36, 318, on=True)
    # Collect ★ next to example sentence area
    fav_star(d, W - 36, 392, on=False)

    # Small collect chip near board tags (bottom of card)
    sticker_chip(d, 28, 498, "tree ★ 收藏", fill=PILL, pad_x=10, h=24, fsize=10, outline=LIME)

    # Sticky actions if fig2 has none / partial — place above footer animals
    rr(d, (16, 560, W - 16, 592), 14, PILL, MUTED, 1)
    txt(d, (W // 2, 576), "🎬  看影视例句 · tree", font(12, True), TEXT, anchor="mm")
    rr(d, (16, 602, 186, 634), 14, PILL, CORAL, 1)
    txt(d, (101, 618), "老师停下", font(12, True), CORAL, anchor="mm")
    rr(d, (198, 602, W - 16, 634), 14, PILL, CYAN, 1)
    txt(d, (276, 618), "听示范句", font(12, True), CYAN, anchor="mm")
    rr(d, (16, 644, W - 16, 682), 16, MINT_BTN)
    txt(d, (W // 2, 663), "继续听下一段  →", font(14, True), "#102018", anchor="mm")
    return img


def frame_score() -> Image.Image:
    img = base_scene()
    img = soft_panel(img, (14, 90, W - 14, 680), radius=28, fill="#160E38", outline=LAVENDER, alpha=215)
    d = ImageDraw.Draw(img)
    img = paste_logo_overlay(img, (14, 40), 30)
    d = ImageDraw.Draw(img)
    txt(d, (W // 2, 112), "跟读打分", font(16, True), TEXT, anchor="mm")

    rr(d, (28, 150, W - 28, 220), 16, CARD, CYAN, 1)
    txt(d, (44, 164), "参考句（可收藏 ★）", font(10), MUTED)
    txt(d, (44, 186), "The old tree stands firm.", font(13, True), CYAN)
    fav_star(d, W - 48, 190, on=False)

    rr(d, (28, 240, W - 28, 292), 18, CORAL)
    txt(d, (W // 2, 266), "停止录音", font(14, True), "#FFFFFF", anchor="mm")

    d.ellipse((48, 320, 148, 420), outline=hex_rgb(LIME), width=8)
    txt(d, (98, 360), "92", font(28, True), TEXT, anchor="mm")
    txt(d, (98, 436), "匹配分", font(11), MUTED, anchor="mm")
    draw_star(d, 140, 330, r=7, fill=GOLD)

    words = "the old tree stands firm".split()
    x, y = 168, 330
    for i, w in enumerate(words):
        col = "#5FCF6A" if i % 2 == 0 else "#4CB87A"
        tw = sticker_chip(d, x, y, w, fill=col, pad_x=8, h=24, fsize=10, outline="#E8FFF0")
        x += tw + 6
        if x > W - 40:
            x = 168
            y += 30

    rr(d, (28, 480, W - 28, 530), 18, MINT_BTN)
    txt(d, (W // 2, 505), "完成并继续", font(14, True), "#102018", anchor="mm")
    txt(d, (W // 2, 560), "底图未改 · 仅叠打分 UI", font(10), MUTED, anchor="mm")
    return img


def frame_celebrate() -> Image.Image:
    img = base_scene()
    img = soft_panel(img, (28, 140, W - 28, 580), radius=32, fill="#160E38", outline=LIME, alpha=220)
    d = ImageDraw.Draw(img)
    img = paste_logo_overlay(img, (14, 40), 30)
    d = ImageDraw.Draw(img)

    for cx, cy, r in ((W // 2 - 70, 180, 9), (W // 2 + 72, 188, 8), (W // 2, 200, 6)):
        draw_star(d, cx, cy, r=r, fill=GOLD)

    txt(d, (W // 2, 250), "太棒了！", font(24, True), TEXT, anchor="mm")
    rr(d, (W // 2 - 48, 274, W // 2 + 48, 298), 12, "#1F3A28")
    txt(d, (W // 2, 286), "得分 92", font(13, True), LIME, anchor="mm")

    for i in range(3):
        draw_star(d, W // 2 - 64 + i * 64, 350, r=20, fill=GOLD)

    txt(d, (W // 2, 410), "That sounded natural — nice work!", font(12), MUTED, anchor="mm")
    sticker_chip(
        d, W // 2 - 70, 438, "★ Super star!", fill=LAVENDER, pad_x=14, h=28, fsize=12, outline="#FFFFFF"
    )

    rr(d, (56, 490, W - 56, 532), 18, MINT_BTN)
    txt(d, (W // 2, 511), "继续上课", font(15, True), "#102018", anchor="mm")
    return img


FRAMES = (
    ("00_styleboard", "00 伴学课程 · 用户底图视觉板", frame_styleboard),
    ("01_lobby", "01 互动识词课 · 开课大厅（用户底图）", frame_lobby),
    ("02_teach", "02 讲解舞台 · 用户 fig2 + 收藏（未重绘）", frame_teach),
    ("03_score", "03 打分半屏（用户底图）", frame_score),
    ("04_celebrate", "04 得星鼓励弹窗（用户底图）", frame_celebrate),
)


def write_pen() -> None:
    children = []
    x = 0
    for slug, name, _ in FRAMES:
        children.append(
            {
                "type": "frame",
                "id": f"companion-course-{slug}",
                "name": name,
                "x": x,
                "y": 0,
                "width": W,
                "height": H,
                "fill": "#2A1458",
                "layout": "none",
                "clip": True,
                "children": [
                    {
                        "type": "text",
                        "id": f"note-{slug}",
                        "x": 20,
                        "y": 20,
                        "content": (
                            f"{name}\n"
                            f"PNG: exports/photo-tutor-course/{slug}.png\n"
                            "BG: exports/photo-tutor-course/bg_night_sky_user.jpg\n"
                            "User fig2 as background — DO NOT redraw scenery.\n"
                            "Overlay UI only; mask AI生成; keep brand logos.\n"
                            "Collect ★ + short hooks."
                        ),
                        "fontFamily": "Inter",
                        "fontSize": 12,
                        "fill": TEXT,
                    }
                ],
            }
        )
        x += W + 48
    doc = {
        "version": "2.22",
        "children": children,
        "notes": [
            "Background = user fig2 JPG (unchanged scenery).",
            "Do not regenerate stars/clouds/trees/animals.",
            "Mask AI生成 watermark; keep Acquire English / 爱快英语 overlays.",
            "Collect ★ on words & sentences; short hooks only.",
            "Awaiting visual confirmation — no Flutter skin until approved.",
        ],
        "brief": "伴学课程 · 用户 fig2 底图 + UI 叠层",
        "primaryTheme": "user-fig2-bg-overlay",
        "atmosphereRef": "bg_night_sky_user.jpg — user artwork, overlay chrome only",
    }
    PEN_PATH.write_text(json.dumps(doc, ensure_ascii=False, indent=2), encoding="utf-8")


def main() -> None:
    EXPORT.mkdir(parents=True, exist_ok=True)
    ensure_user_bg()
    write_pen()
    readme = [
        "# 伴学课程 / 互动识词课 · 用户 fig2 底图确认稿",
        "",
        "**底图未重绘**：直接使用用户提供的 fig2 夜空插画。",
        "",
        f"- 底图副本：`{(EXPORT / 'bg_night_sky_user.jpg').resolve()}`",
        "- 仅叠 UI（标题/卡片/按钮/收藏 ★/品牌 logo）",
        "- 遮罩去掉「AI生成」水印；保留 Acquire English / 爱快英语",
        "",
        "源：`apps/mobile/design/photo_tutor_course.pen`",
        "渲染：`photo_tutor_course_render.py`",
        "",
        "**请确认下列 PNG 后再做完整 Flutter 视觉重写。**",
        "",
    ]
    for slug, name, fn in FRAMES:
        path = EXPORT / f"{slug}.png"
        fn().save(path, "PNG")
        abs_path = path.resolve()
        readme.append(f"- **{name}**: `{abs_path}`")
        print(abs_path)
    (EXPORT / "README.md").write_text("\n".join(readme) + "\n", encoding="utf-8")
    print(f"Wrote {PEN_PATH}")
    print(f"BG {(EXPORT / 'bg_night_sky_user.jpg').resolve()}")


if __name__ == "__main__":
    main()
