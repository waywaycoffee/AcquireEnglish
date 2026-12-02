#!/usr/bin/env python3
"""Companion course / 互动识词课 — 3D cartoon night-sky redesign (fig2).

Shared visual system for 伴学课程 (photo tutor interactive + related):
  · deep violet night sky · glowing stars · soft clouds
  · circular teacher avatar · luminous content card
  · cute animals + grass footer · Acquire English / 爱快英语 logos
  · NO watermarks / AI生成 tags
  · collect ★ on words & example sentences

Frames (390×844):
  00 styleboard — shared tokens
  01 lobby
  02 teach     (matches fig2 closely)
  03 score
  04 celebrate

Pencil MCP unavailable → Pillow PNG is confirmation source; .pen mirrors frames.
Awaiting visual confirmation — do NOT Flutter-skin until approved.
"""
from __future__ import annotations

import json
import math
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent
PEN_PATH = ROOT / "photo_tutor_course.pen"
EXPORT = ROOT / "exports" / "photo-tutor-course"
ASSETS = ROOT.parent / "assets" / "img"
LOGO_AE = ASSETS / "logo_ae.png"
LOGO_LOCKUP = ASSETS / "logo_lockup.png"
TEACHER = ASSETS / "digital_human" / "emma-cartoon.webp"

W, H = 390, 844

# —— Night-sky cartoon tokens (fig2) ——
SKY_TOP = "#2A1458"
SKY_MID = "#3D1F7A"
SKY_LOW = "#1A0F3A"
CARD = "#14203A"
CARD_GLOW = "#4AA8FF"
LIME = "#B8F24A"
CYAN = "#5EE7FF"
STAR = "#FFE566"
CLOUD = "#F4F0FF"
GRASS = "#2F8F4A"
TREE = "#5FCF6A"
TREE_GLOW = "#A8F07A"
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
        "C:/Windows/Fonts/msyhbd.ttc" if bold else "C:/Windows/Fonts/msyh.ttc",
    )
    for path in candidates:
        try:
            return ImageFont.truetype(path, size, index=0)
        except OSError:
            continue
    return ImageFont.load_default()


def font_script(size: int) -> ImageFont.ImageFont:
    for path in (
        "/System/Library/Fonts/Supplemental/Snell Roundhand.ttc",
        "/System/Library/Fonts/Supplemental/Brush Script.ttf",
        "/Library/Fonts/Arial Unicode.ttf",
    ):
        try:
            return ImageFont.truetype(path, size, index=0)
        except OSError:
            continue
    return font(size, True)


def rr(draw: ImageDraw.ImageDraw, box, r, fill, outline=None, width=1):
    fill_c = hex_rgb(fill) if isinstance(fill, str) else fill
    out_c = hex_rgb(outline) if outline else None
    draw.rounded_rectangle(box, radius=r, fill=fill_c, outline=out_c, width=width)


def txt(draw, xy, s, f, fill, anchor=None):
    draw.text(xy, s, font=f, fill=hex_rgb(fill) if isinstance(fill, str) else fill, anchor=anchor)


def draw_star(draw, cx, cy, r=5, fill=STAR, points=5):
    coords = []
    for i in range(points * 2):
        ang = -math.pi / 2 + i * math.pi / points
        rad = r if i % 2 == 0 else r * 0.42
        coords.append((cx + rad * math.cos(ang), cy + rad * math.sin(ang)))
    draw.polygon(coords, fill=hex_rgb(fill))


def glow_disk(img: Image.Image, cx, cy, r, color, alpha=90) -> Image.Image:
    layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=hex_rgba(color, alpha))
    layer = layer.filter(ImageFilter.GaussianBlur(max(2, r // 3)))
    return Image.alpha_composite(img.convert("RGBA"), layer)


def soft_shadow(base: Image.Image, box, radius=18, blur=12, alpha=70) -> Image.Image:
    x0, y0, x1, y1 = [int(v) for v in box]
    layer = Image.new("RGBA", base.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    d.rounded_rectangle((x0 + 2, y0 + 6, x1 + 2, y1 + 8), radius=radius, fill=(20, 10, 50, alpha))
    layer = layer.filter(ImageFilter.GaussianBlur(blur))
    return Image.alpha_composite(base.convert("RGBA"), layer)


def paint_night_sky() -> Image.Image:
    """Deep violet gradient + stars + soft clouds (fig2 atmosphere)."""
    img = Image.new("RGB", (W, H), SKY_MID)
    d = ImageDraw.Draw(img)
    for y in range(H):
        t = y / max(1, H - 1)
        if t < 0.45:
            u = t / 0.45
            c0, c1 = hex_rgb(SKY_TOP), hex_rgb(SKY_MID)
        else:
            u = (t - 0.45) / 0.55
            c0, c1 = hex_rgb(SKY_MID), hex_rgb(SKY_LOW)
        col = tuple(int(c0[i] + (c1[i] - c0[i]) * u) for i in range(3))
        d.line([(0, y), (W, y)], fill=col)

    base = img.convert("RGBA")
    stars = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    sd = ImageDraw.Draw(stars)
    placements = [
        (28, 72, 7), (62, 118, 4), (110, 58, 3), (168, 96, 5),
        (230, 48, 4), (292, 88, 8), (340, 56, 4), (368, 130, 5),
        (40, 200, 3), (320, 210, 4), (180, 160, 3), (360, 280, 3),
        (24, 360, 4), (370, 400, 5), (80, 480, 3), (300, 520, 4),
        (50, 600, 3), (340, 620, 4), (200, 700, 3), (120, 740, 4),
    ]
    for cx, cy, r in placements:
        # glow halo
        sd.ellipse((cx - r * 2, cy - r * 2, cx + r * 2, cy + r * 2), fill=hex_rgba(STAR, 45))
        draw_star(sd, cx, cy, r=r, fill=STAR)
    for cx, cy in [(90, 150), (260, 140), (150, 240), (310, 340), (70, 420)]:
        sd.ellipse((cx - 1, cy - 1, cx + 2, cy + 2), fill=hex_rgba("#FFFFFF", 200))
    stars = stars.filter(ImageFilter.GaussianBlur(0.4))
    out = Image.alpha_composite(base, stars)

    # soft clouds
    clouds = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    cd = ImageDraw.Draw(clouds)
    def puff(cx, cy, scale=1.0, a=120):
        s = scale
        parts = [
            (cx - int(28 * s), cy - int(6 * s), cx + int(4 * s), cy + int(18 * s)),
            (cx - int(8 * s), cy - int(16 * s), cx + int(28 * s), cy + int(12 * s)),
            (cx + int(8 * s), cy - int(4 * s), cx + int(42 * s), cy + int(20 * s)),
            (cx - int(18 * s), cy + int(2 * s), cx + int(20 * s), cy + int(24 * s)),
        ]
        for box in parts:
            cd.ellipse(box, fill=hex_rgba(CLOUD, a))
    puff(70, 280, 1.15, 100)
    puff(310, 250, 1.0, 95)
    puff(40, 520, 0.9, 80)
    puff(330, 560, 1.05, 85)
    clouds = clouds.filter(ImageFilter.GaussianBlur(1.2))
    out = Image.alpha_composite(out, clouds)
    return out.convert("RGB")


def paint_footer_scene(img: Image.Image) -> Image.Image:
    """Grass + glowing trees + cat & puppy + brand script (fig2 footer)."""
    base = img.convert("RGBA")
    layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    # grass mound
    d.ellipse((-40, H - 120, W + 40, H + 60), fill=hex_rgba(GRASS, 230))
    d.ellipse((40, H - 100, W - 40, H + 40), fill=hex_rgba("#3AA85A", 200))

    def tree(cx, cy, scale=1.0):
        s = scale
        # glow
        d.ellipse(
            (cx - int(36 * s), cy - int(40 * s), cx + int(36 * s), cy + int(20 * s)),
            fill=hex_rgba(TREE_GLOW, 70),
        )
        # trunk
        d.rectangle(
            (cx - int(5 * s), cy + int(8 * s), cx + int(5 * s), cy + int(28 * s)),
            fill=hex_rgba("#8B5A3C"),
        )
        # canopy
        d.ellipse(
            (cx - int(28 * s), cy - int(28 * s), cx + int(28 * s), cy + int(16 * s)),
            fill=hex_rgba(TREE),
        )
        d.ellipse(
            (cx - int(20 * s), cy - int(36 * s), cx + int(20 * s), cy),
            fill=hex_rgba(TREE_GLOW, 220),
        )

    tree(58, H - 78, 1.05)
    tree(W - 58, H - 74, 0.95)

    # orange tabby cat (left of center)
    cx, cy = W // 2 - 34, H - 58
    d.ellipse((cx - 18, cy - 10, cx + 18, cy + 16), fill=hex_rgba("#F0A050"))
    d.ellipse((cx - 14, cy - 22, cx + 10, cy + 2), fill=hex_rgba("#F0A050"))  # head
    d.polygon([(cx - 12, cy - 20), (cx - 18, cy - 32), (cx - 4, cy - 24)], fill=hex_rgba("#E09040"))
    d.polygon([(cx + 2, cy - 20), (cx + 10, cy - 32), (cx + 8, cy - 18)], fill=hex_rgba("#E09040"))
    d.ellipse((cx - 8, cy - 16, cx - 4, cy - 12), fill=hex_rgba("#2A2018"))
    d.ellipse((cx + 0, cy - 16, cx + 4, cy - 12), fill=hex_rgba("#2A2018"))
    d.ellipse((cx - 10, cy - 8, cx + 6, cy + 2), fill=hex_rgba("#FFD8A8", 180))  # belly stripe soft

    # brown puppy
    px, py = W // 2 + 36, H - 56
    d.ellipse((px - 18, py - 8, px + 20, py + 16), fill=hex_rgba("#A86A3A"))
    d.ellipse((px - 12, py - 20, px + 14, py + 2), fill=hex_rgba("#B87848"))
    d.ellipse((px - 18, py - 16, px - 6, py - 4), fill=hex_rgba("#A86A3A"))  # ear
    d.ellipse((px + 6, py - 16, px + 18, py - 4), fill=hex_rgba("#A86A3A"))
    d.ellipse((px - 4, py - 12, px + 0, py - 8), fill=hex_rgba("#2A2018"))
    d.ellipse((px + 4, py - 12, px + 8, py - 8), fill=hex_rgba("#2A2018"))
    d.ellipse((px - 2, py - 6, px + 6, py + 2), fill=hex_rgba("#E8C8A0", 200))

    layer = layer.filter(ImageFilter.GaussianBlur(0.2))
    out = Image.alpha_composite(base, layer)
    d2 = ImageDraw.Draw(out)
    txt(d2, (W // 2, H - 22), "Acquire English", font_script(18), TEXT, anchor="mm")
    txt(d2, (W // 2, H - 6), "爱快英语", font(10, True), MUTED, anchor="mm")
    return out.convert("RGB")


def paste_logo(img: Image.Image, xy=(14, 42), size=36) -> Image.Image:
    path = LOGO_AE if LOGO_AE.exists() else LOGO_LOCKUP
    if not path.exists():
        d = ImageDraw.Draw(img)
        rr(d, (xy[0], xy[1], xy[0] + size, xy[1] + size), 10, LAVENDER)
        txt(d, (xy[0] + size // 2, xy[1] + size // 2), "AQ", font(14, True), TEXT, anchor="mm")
        return img
    mark = Image.open(path).convert("RGBA").resize((size, size), Image.Resampling.LANCZOS)
    base = img.convert("RGBA")
    base.alpha_composite(mark, dest=xy)
    d = ImageDraw.Draw(base)
    txt(d, (xy[0] + size + 6, xy[1] + 4), "Acquire English", font(10, True), TEXT)
    txt(d, (xy[0] + size + 6, xy[1] + 18), "爱快英语", font(9), MUTED)
    return base.convert("RGB")


def _teacher_face_rgba() -> Image.Image | None:
    """emma-cartoon.webp is a 3×3 lip atlas — crop one friendly cell."""
    if not TEACHER.exists():
        return None
    atlas = Image.open(TEACHER).convert("RGBA")
    cw, ch = atlas.size[0] // 3, atlas.size[1] // 3
    # Center cell (neutral / speak) reads best as a portrait.
    return atlas.crop((cw, ch, cw * 2, ch * 2))


def paste_teacher_circle(img: Image.Image, cx: int, cy: int, r: int = 54) -> Image.Image:
    base = img.convert("RGBA")
    # outer glow ring
    glow = Image.new("RGBA", img.size, (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    gd.ellipse((cx - r - 10, cy - r - 10, cx + r + 10, cy + r + 10), fill=hex_rgba(CYAN, 70))
    glow = glow.filter(ImageFilter.GaussianBlur(8))
    base = Image.alpha_composite(base, glow)

    ring = Image.new("RGBA", img.size, (0, 0, 0, 0))
    rd = ImageDraw.Draw(ring)
    rd.ellipse((cx - r - 4, cy - r - 4, cx + r + 4, cy + r + 4), fill=hex_rgba("#FFFFFF", 230))
    rd.ellipse((cx - r - 1, cy - r - 1, cx + r + 1, cy + r + 1), fill=hex_rgba(LAVENDER, 255))
    base = Image.alpha_composite(base, ring)

    face_src = _teacher_face_rgba()
    if face_src is not None:
        face = face_src.resize((r * 2, r * 2), Image.Resampling.LANCZOS)
        mask = Image.new("L", (r * 2, r * 2), 0)
        ImageDraw.Draw(mask).ellipse((0, 0, r * 2 - 1, r * 2 - 1), fill=255)
        face.putalpha(mask)
        base.alpha_composite(face, dest=(cx - r, cy - r))
    else:
        d = ImageDraw.Draw(base)
        d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=hex_rgba("#F0C4A8"))
    return base.convert("RGB")


def status_bar(draw, y=12):
    txt(draw, (24, y), "9:41", font(13, True), TEXT)
    txt(draw, (W - 24, y), "5G  ██", font(11), MUTED, anchor="ra")


def home_indicator(draw, y: int = H - 10):
    rr(draw, (W // 2 - 50, y - 3, W // 2 + 50, y + 2), 3, "#FFFFFF")


def sticker_chip(draw, x, y, label, *, fill=PILL, text_c=TEXT, pad_x=12, h=26, fsize=11, outline=None):
    f = font(fsize, True)
    bbox = f.getbbox(label)
    tw = (bbox[2] - bbox[0]) if bbox else len(label) * 7
    w = tw + pad_x * 2
    rr(draw, (x, y, x + w, y + h), h // 2, fill, outline=outline or CYAN, width=1)
    txt(draw, (x + w // 2, y + h // 2), label, f, text_c, anchor="mm")
    return w


def fav_star(draw, cx, cy, on=False):
    draw_star(draw, cx, cy, r=9, fill=GOLD if on else "#D0C8E8")
    if on:
        draw_star(draw, cx - 2, cy - 2, r=3, fill="#FFF6C8")


# ───────────────────────── Frames ─────────────────────────


def frame_styleboard() -> Image.Image:
    img = paint_night_sky()
    d = ImageDraw.Draw(img)
    status_bar(d)
    img = paste_logo(img, (16, 40), 40)
    d = ImageDraw.Draw(img)
    txt(d, (W // 2, 100), "伴学课程 · 视觉系统", font(16, True), LIME, anchor="mm")
    txt(d, (W // 2, 122), "Companion Course · Night Sky Cartoon", font(11), MUTED, anchor="mm")

    swatches = [
        (SKY_TOP, "sky top"), (SKY_MID, "sky mid"), (CARD, "card"),
        (LIME, "lime title"), (CYAN, "cyan line"), (STAR, "star"),
        (TREE, "tree"), (MINT_BTN, "CTA"),
    ]
    x, y = 24, 150
    for col, name in swatches:
        rr(d, (x, y, x + 72, y + 48), 12, col)
        txt(d, (x + 36, y + 58), name, font(9), MUTED, anchor="mm")
        x += 86
        if x > W - 80:
            x = 24
            y += 86

    rr(d, (24, 340, W - 24, 430), 18, CARD, CARD_GLOW, 2)
    txt(d, (40, 358), "Rules", font(13, True), CYAN)
    txt(
        d,
        (40, 382),
        "· Keep Acquire English + 爱快英语 logos\n"
        "· No AI生成 / watermark\n"
        "· Words & sentences collectible ★",
        font(11),
        TEXT,
    )
    rr(d, (24, 450, W - 24, 520), 18, CARD, LIME, 2)
    txt(d, (40, 468), "Hook copy", font(13, True), LIME)
    txt(d, (40, 492), "短钩子即可：「从这棵树说起」— 勿长套话", font(12), TEXT)
    img = paint_footer_scene(img)
    return img


def frame_lobby() -> Image.Image:
    img = paint_night_sky()
    img = soft_shadow(img, (16, 200, W - 16, 360), radius=24, blur=14, alpha=80)
    d = ImageDraw.Draw(img)
    status_bar(d)
    img = paste_logo(img, (14, 40), 34)
    d = ImageDraw.Draw(img)
    txt(d, (W - 20, 48), "✕", font(16, True), MUTED, anchor="ra")
    txt(d, (W // 2, 88), "互动识词课", font(18, True), TEXT, anchor="mm")
    rr(d, (W // 2 - 90, 108, W // 2 + 90, 128), 10, PILL)
    txt(d, (W // 2, 118), "认物 → 精讲 → 跟读", font(10, True), CYAN, anchor="mm")

    img = paste_teacher_circle(img, W // 2, 190, r=48)
    d = ImageDraw.Draw(img)
    txt(d, (W // 2, 252), "老师准备好了", font(11, True), MUTED, anchor="mm")

    rr(d, (16, 272, W - 16, 400), 22, CARD, CARD_GLOW, 2)
    txt(d, (32, 288), "照片里的词", font(12, True), CYAN)
    x = 28
    for lab, col in (("tree ★", TREE), ("bush", CYAN), ("jeans", LAVENDER), ("sweater", CORAL)):
        w = sticker_chip(d, x, 318, lab, fill=col if lab.startswith("tree") else PILL, pad_x=12, h=28, fsize=12)
        x += w + 8
    txt(d, (32, 362), "点词可收藏进生词本 · 勾选后开课", font(11), MUTED)

    rr(d, (16, 418, W - 16, 500), 18, CARD, LAVENDER, 1)
    txt(d, (32, 434), "上课老师", font(12, True), TEXT)
    rr(d, (28, 458, 180, 486), 12, LAVENDER)
    txt(d, (104, 472), "中教 · 中英夹杂", font(11, True), "#1A1030", anchor="mm")
    rr(d, (196, 458, W - 28, 486), 12, PILL, MUTED, 1)
    txt(d, (268, 472), "纯外教", font(11, True), TEXT, anchor="mm")

    rr(d, (16, 520, W - 16, 586), 22, MINT_BTN)
    draw_star(d, W // 2 - 70, 553, r=8, fill="#FFF6C8")
    txt(d, (W // 2 + 8, 542), "开始互动课", font(16, True), "#102018", anchor="mm")
    txt(d, (W // 2, 566), "听讲 · 开口 · 得星", font(11), "#1A3A28", anchor="mm")

    img = paint_footer_scene(img)
    return img


def frame_teach() -> Image.Image:
    """Primary frame matching fig2 teach UI."""
    img = paint_night_sky()
    d = ImageDraw.Draw(img)
    status_bar(d)
    img = paste_logo(img, (12, 38), 32)
    d = ImageDraw.Draw(img)

    # short hook (精简) + progress — no AI watermark
    txt(d, (W // 2, 48), "从这棵树说起", font(14, True), TEXT, anchor="mm")
    txt(d, (W - 20, 48), "2/7", font(12, True), MUTED, anchor="ra")
    rr(d, (70, 68, W - 70, 76), 4, PILL)
    rr(d, (70, 68, 150, 76), 4, LIME)

    img = paste_teacher_circle(img, W // 2, 148, r=52)
    d = ImageDraw.Draw(img)
    txt(d, (W // 2, 214), "老师正在讲解…", font(11, True), MUTED, anchor="mm")

    # luminous content card + glitter (leave room above footer/CTA)
    card_bottom = 500
    img = soft_shadow(img, (18, 232, W - 18, card_bottom), radius=26, blur=16, alpha=90)
    img = glow_disk(img, 40, 260, 18, CYAN, 50)
    img = glow_disk(img, W - 36, 460, 16, LIME, 45)
    img = glow_disk(img, W - 50, 300, 10, STAR, 55)
    d = ImageDraw.Draw(img)
    rr(d, (18, 232, W - 18, card_bottom), 26, CARD, CARD_GLOW, 2)

    # card header + collect ★
    txt(d, (36, 248), "📖  讲解", font(12, True), CYAN)
    txt(d, (110, 250), "老师正在讲解", font(11), MUTED)
    fav_star(d, W - 42, 258, on=True)

    # lime glowing title
    title = "词源小故事: tree 和 true 是亲戚"
    for ox, oy in ((0, 0), (1, 0), (-1, 0), (0, 1)):
        txt(d, (32 + ox, 280 + oy), title, font(14, True), "#6A9A20")
    txt(d, (32, 280), title, font(14, True), LIME)

    # cyan example sentence + star collect
    demo = "The old tree stands firm in the wind."
    txt(d, (32, 318), demo, font(13, True), CYAN)
    fav_star(d, W - 42, 326, on=False)

    body = (
        "tree 来自古英语 treow，本来就有「木头、坚固」的意思；\n"
        "true（真实/可靠）也是同一家人——像大树一样立得住。"
    )
    txt(d, (32, 350), body, font(12), "#D8D2EC")

    x = 28
    for lab in ("古英语 treow = 木头、坚固", "tree ★ 收藏"):
        w = sticker_chip(
            d, x, 418, lab, fill=PILL, pad_x=10, h=26, fsize=10,
            outline=LIME if "收藏" in lab else CYAN,
        )
        x += w + 8

    # sticky dock — above grass footer
    rr(d, (0, 512, W, H - 110), 0, "#1A1040")
    rr(d, (16, 524, W - 16, 556), 14, PILL, MUTED, 1)
    txt(d, (W // 2, 540), "🎬  看影视例句 · tree", font(12, True), TEXT, anchor="mm")

    rr(d, (16, 566, 186, 600), 14, PILL, CORAL, 1)
    txt(d, (101, 583), "老师停下", font(12, True), CORAL, anchor="mm")
    rr(d, (198, 566, W - 16, 600), 14, PILL, CYAN, 1)
    txt(d, (276, 583), "听示范句", font(12, True), CYAN, anchor="mm")

    rr(d, (16, 612, W - 16, 652), 16, MINT_BTN)
    txt(d, (W // 2, 632), "继续听下一段  →", font(14, True), "#102018", anchor="mm")

    img = paint_footer_scene(img)
    return img


def frame_score() -> Image.Image:
    img = paint_night_sky()
    d = ImageDraw.Draw(img)
    status_bar(d)
    img = paste_logo(img, (14, 40), 32)
    d = ImageDraw.Draw(img)
    txt(d, (W // 2, 48), "跟读打分", font(14, True), TEXT, anchor="mm")

    img = paste_teacher_circle(img, W // 2, 130, r=40)
    d = ImageDraw.Draw(img)

    img = soft_shadow(img, (14, 200, W - 14, H - 100), radius=28, blur=14, alpha=85)
    d = ImageDraw.Draw(img)
    rr(d, (14, 200, W - 14, H - 100), 28, CARD, LAVENDER, 2)
    txt(d, (36, 220), "🎤  发音评测", font(14, True), LAVENDER)
    fav_star(d, W - 42, 228, on=False)

    rr(d, (28, 256, W - 28, 320), 16, PILL, CYAN, 1)
    txt(d, (40, 268), "参考句（可收藏）", font(10), MUTED)
    txt(d, (40, 290), "The old tree stands firm.", font(13, True), CYAN)

    rr(d, (28, 340, W - 28, 392), 18, CORAL)
    txt(d, (W // 2, 366), "停止录音", font(14, True), "#FFFFFF", anchor="mm")

    # score ring
    d.ellipse((48, 420, 148, 520), outline=hex_rgb(LIME), width=8)
    txt(d, (98, 460), "92", font(28, True), TEXT, anchor="mm")
    txt(d, (98, 536), "匹配分", font(11), MUTED, anchor="mm")
    draw_star(d, 140, 430, r=7, fill=GOLD)

    words = "the old tree stands firm".split()
    x, y = 168, 430
    for i, w in enumerate(words):
        col = TREE if i % 2 == 0 else "#4CB87A"
        tw = sticker_chip(d, x, y, w, fill=col, pad_x=8, h=24, fsize=10, outline="#E8FFF0")
        x += tw + 6
        if x > W - 40:
            x = 168
            y += 30

    rr(d, (28, 560, W - 28, 610), 18, MINT_BTN)
    txt(d, (W // 2, 585), "完成并继续", font(14, True), "#102018", anchor="mm")

    img = paint_footer_scene(img)
    return img


def frame_celebrate() -> Image.Image:
    img = paint_night_sky()
    base = img.convert("RGBA")
    conf = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    cd = ImageDraw.Draw(conf)
    for cx, cy, r in [
        (40, 100, 8), (90, 160, 5), (320, 90, 9), (350, 180, 6),
        (60, 620, 5), (330, 640, 7), (200, 80, 4), (280, 680, 4),
    ]:
        draw_star(cd, cx, cy, r=r, fill=STAR)
        cd.ellipse((cx - r * 2, cy - r * 2, cx + r * 2, cy + r * 2), fill=hex_rgba(STAR, 35))
    conf = conf.filter(ImageFilter.GaussianBlur(0.5))
    img = Image.alpha_composite(base, conf).convert("RGB")

    img = soft_shadow(img, (28, 160, W - 28, 580), radius=32, blur=18, alpha=90)
    d = ImageDraw.Draw(img)
    status_bar(d)
    img = paste_logo(img, (14, 40), 32)

    rr(d, (28, 160, W - 28, 580), 32, CARD, LIME, 3)
    img = paste_teacher_circle(img, W // 2, 220, r=46)
    d = ImageDraw.Draw(img)
    draw_star(d, W // 2 - 70, 190, r=9, fill=GOLD)
    draw_star(d, W // 2 + 72, 198, r=8, fill=CYAN)

    txt(d, (W // 2, 300), "太棒了！", font(24, True), TEXT, anchor="mm")
    rr(d, (W // 2 - 48, 322, W // 2 + 48, 346), 12, "#1F3A28")
    txt(d, (W // 2, 334), "得分 92", font(13, True), LIME, anchor="mm")

    for i in range(3):
        draw_star(d, W // 2 - 64 + i * 64, 390, r=20, fill=GOLD)

    txt(d, (W // 2, 450), "That sounded natural — nice work!", font(12), MUTED, anchor="mm")
    sticker_chip(d, W // 2 - 70, 478, "★ Super star!", fill=LAVENDER, pad_x=14, h=28, fsize=12, outline="#FFFFFF")

    rr(d, (56, 520, W - 56, 562), 18, MINT_BTN)
    txt(d, (W // 2, 541), "继续上课", font(15, True), "#102018", anchor="mm")

    img = paint_footer_scene(img)
    return img


FRAMES = (
    ("00_styleboard", "00 伴学课程 · 夜空卡通视觉板", frame_styleboard),
    ("01_lobby", "01 互动识词课 · 开课大厅（夜空卡通）", frame_lobby),
    ("02_teach", "02 讲解舞台 · 收藏+短钩子（夜空卡通）", frame_teach),
    ("03_score", "03 打分半屏（夜空卡通）", frame_score),
    ("04_celebrate", "04 得星鼓励弹窗（夜空卡通）", frame_celebrate),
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
                "fill": SKY_MID,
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
                            "Direction: 3D cartoon night-sky companion system\n"
                            "· violet sky · glowing stars/clouds · circular teacher\n"
                            "· luminous card · lime title · cute animals footer\n"
                            "· logos OK · NO AI生成 watermark · collect ★"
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
            "Companion course visual system (互动识词课 + 伴学 related).",
            "Atmosphere: fig2 night-sky — violet gradient, stars, clouds, animals.",
            "Keep Acquire English / 爱快英语; strip AI生成 watermarks.",
            "Collect ★ on photo words, lesson words, and example sentences.",
            "Hooks short only (e.g. 从这棵树说起).",
            "Awaiting visual confirmation — do not Flutter rewrite until approved.",
        ],
        "brief": "伴学课程 · 3D卡通夜空视觉系统（fig2）",
        "primaryTheme": "night-sky-cartoon-kids",
        "atmosphereRef": "fig2 violet night sky · luminous card · circular teacher · animals",
    }
    PEN_PATH.write_text(json.dumps(doc, ensure_ascii=False, indent=2), encoding="utf-8")


def main() -> None:
    EXPORT.mkdir(parents=True, exist_ok=True)
    write_pen()
    readme = [
        "# 伴学课程 / 互动识词课 · 夜空卡通确认稿",
        "",
        "方向：**3D cartoon night-sky**（对齐 fig2）",
        "",
        "- 深紫夜空、发光星星、软云、草地小动物",
        "- 圆形老师头像、夜光内容卡、酸橙标题、青例句",
        "- 保留 Acquire English / 爱快英语；**无** AI生成水印",
        "- 词与例句可收藏 ★；钩子文案精简",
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


if __name__ == "__main__":
    main()
