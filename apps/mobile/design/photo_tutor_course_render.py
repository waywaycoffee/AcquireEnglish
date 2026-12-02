#!/usr/bin/env python3
"""Companion course / 互动识词课 — Pencil confirm on cleaned user scenery.

CRITICAL: Do NOT redraw night-sky / trees / animals / clouds.
Use cleaned plate `bg_companion_clean.jpg` (watermarks removed + 爱快英语 logo).
Only overlay UI chrome in empty mid sky; keep cat/dog visible.

Frames (390×844):
  00 styleboard — bg + tokens note
  01 lobby
  02 teach     — 收藏 ★ + short hook「从这棵树说起」
  03 score
  04 celebrate

Awaiting visual confirmation — do NOT Flutter-skin until approved.
"""
from __future__ import annotations

import json
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent
PEN_PATH = ROOT / "photo_tutor_course.pen"
EXPORT = ROOT / "exports" / "photo-tutor-course"
CLEAN_BG = EXPORT / "bg_companion_clean.jpg"
USER_BG_COPY = EXPORT / "bg_companion_user.jpg"
USER_BG_SRC = Path(
    "/Users/way/.cursor/projects/Users-way-acquireEnglish/assets/"
    "__2026-12-02_17.29.12-cd42d395-032a-40ef-928a-77df1b613712.jpg"
)
ASSETS = ROOT.parent / "assets" / "img"
LOGO_AE = ASSETS / "logo_ae.png"
LOGO_LOCKUP = ASSETS / "logo_lockup.png"

W, H = 390, 844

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


def ensure_clean_bg() -> Path:
    if CLEAN_BG.exists():
        return CLEAN_BG
    raise FileNotFoundError(
        f"Missing cleaned bg {CLEAN_BG}. Run watermark clean first."
    )


def load_user_bg() -> Image.Image:
    """Cover-fit cleaned companion plate into 390×844 — no scene redraw."""
    src = Image.open(ensure_clean_bg()).convert("RGB")
    sw, sh = src.size
    scale = max(W / sw, H / sh)
    nw, nh = int(sw * scale + 0.5), int(sh * scale + 0.5)
    resized = src.resize((nw, nh), Image.Resampling.LANCZOS)
    left = (nw - W) // 2
    top = (nh - H) // 2
    return resized.crop((left, top, left + W, top + H))


def paste_logo_overlay(img: Image.Image, xy=(12, 36), size=32) -> Image.Image:
    """UI chrome brand lockup (covers plate when panels obscure baked logo)."""
    base = img.convert("RGBA")
    mark_path = LOGO_AE if LOGO_AE.exists() else LOGO_LOCKUP
    if mark_path.exists():
        mark = Image.open(mark_path).convert("RGBA").resize((size, size), Image.Resampling.LANCZOS)
        plate = Image.new("RGBA", (size + 118, size + 8), (0, 0, 0, 0))
        pd = ImageDraw.Draw(plate)
        pd.rounded_rectangle((0, 0, size + 114, size + 6), radius=10, fill=(20, 12, 48, 150))
        base.alpha_composite(plate, dest=(xy[0] - 4, xy[1] - 2))
        base.alpha_composite(mark, dest=xy)
    d = ImageDraw.Draw(base)
    txt(d, (xy[0] + size + 6, xy[1] + 2), "Acquire English", font(10, True), TEXT)
    txt(d, (xy[0] + size + 6, xy[1] + 16), "爱快英语", font(9), MUTED)
    return base.convert("RGB")


def soft_panel(img: Image.Image, box, radius=22, fill=CARD, outline=CARD_GLOW, alpha=220) -> Image.Image:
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
    return load_user_bg()


# ───────────────────────── Frames ─────────────────────────


def frame_styleboard() -> Image.Image:
    img = base_scene()
    # Mid-sky panel only — leave top trees + bottom animals peeking.
    img = soft_panel(img, (16, 150, W - 16, 520), radius=24, fill="#1A1040", outline=LAVENDER, alpha=200)
    d = ImageDraw.Draw(img)
    txt(d, (W // 2, 178), "伴学课程 · 视觉系统", font(16, True), LIME, anchor="mm")
    txt(d, (W // 2, 202), "底图已去水印 + 爱快英语 logo", font(11, True), CYAN, anchor="mm")
    lines = [
        "· 夜空 / 云 / 树 / 猫狗 = 用户原图",
        "· 仅叠 UI 框、按钮、收藏 ★",
        "· 已去「AI生成」「千问」水印",
        "· 左上 爱快英语 · 底 Acquire English",
        "· 钩子精简：从这棵树说起",
    ]
    y = 236
    for line in lines:
        txt(d, (36, y), line, font(12), TEXT)
        y += 28
    swatches = [(LIME, "lime"), (CYAN, "cyan"), (GOLD, "star"), (MINT_BTN, "CTA")]
    x = 36
    for col, name in swatches:
        rr(d, (x, 400, x + 64, 448), 12, col)
        txt(d, (x + 32, 460), name, font(10), MUTED, anchor="mm")
        x += 80
    return img


def frame_lobby() -> Image.Image:
    img = base_scene()
    img = soft_panel(img, (14, 130, W - 14, 620), radius=26, fill="#160E38", outline=CARD_GLOW, alpha=205)
    d = ImageDraw.Draw(img)
    img = paste_logo_overlay(img, (14, 40), 32)
    d = ImageDraw.Draw(img)
    txt(d, (W // 2, 152), "互动识词课", font(18, True), TEXT, anchor="mm")
    rr(d, (W // 2 - 96, 172, W // 2 + 96, 192), 10, PILL)
    txt(d, (W // 2, 182), "认物 → 精讲 → 跟读", font(10, True), CYAN, anchor="mm")

    d.ellipse((W // 2 - 54, 210, W // 2 + 54, 318), outline=hex_rgb(CYAN), width=3)
    txt(d, (W // 2, 332), "老师准备好了", font(11, True), MUTED, anchor="mm")

    rr(d, (28, 350, W - 28, 460), 18, CARD, CARD_GLOW, 2)
    txt(d, (44, 364), "照片里的词（点词收藏 ★）", font(12, True), CYAN)
    x = 40
    for lab, outline in (("tree ★", LIME), ("bush", CYAN), ("jeans", LAVENDER)):
        wchip = sticker_chip(d, x, 396, lab, pad_x=12, h=28, fsize=12, outline=outline)
        x += wchip + 8
    txt(d, (44, 436), "收藏进生词本 · 勾选后开课", font(11), MUTED)

    rr(d, (28, 476, W - 28, 548), 16, CARD, LAVENDER, 1)
    txt(d, (44, 490), "上课老师", font(12, True), TEXT)
    rr(d, (40, 512, 188, 540), 12, LAVENDER)
    txt(d, (114, 526), "中教 · 中英夹杂", font(11, True), "#1A1030", anchor="mm")
    rr(d, (200, 512, W - 40, 540), 12, PILL, MUTED, 1)
    txt(d, (270, 526), "纯外教", font(11, True), TEXT, anchor="mm")

    rr(d, (28, 560, W - 28, 608), 20, MINT_BTN)
    draw_star(d, W // 2 - 72, 584, r=8, fill="#FFF6C8")
    txt(d, (W // 2 + 6, 584), "开始互动课", font(16, True), "#102018", anchor="mm")
    return img


def frame_teach() -> Image.Image:
    """Mid-sky teach card; scenery + animals stay visible."""
    img = base_scene()
    # Floating lesson card in empty mid sky
    img = soft_panel(img, (18, 168, W - 18, 470), radius=22, fill="#160E38", outline=CARD_GLOW, alpha=215)
    d = ImageDraw.Draw(img)

    # Short hook
    sticker_chip(d, 28, 184, "从这棵树说起", fill=PILL, pad_x=12, h=26, fsize=12, outline=LIME)
    fav_star(d, W - 40, 198, on=True)

    txt(d, (32, 228), "tree", font(22, True), LIME)
    txt(d, (32, 258), "/triː/ · 树", font(13), CYAN)
    txt(d, (32, 290), "这棵会发光的树，就是今天的主角。", font(12), TEXT)
    txt(d, (32, 316), "先听一句，再跟老师念。", font(12), MUTED)

    rr(d, (28, 348, W - 28, 402), 14, PILL, CYAN, 1)
    txt(d, (44, 362), "例：The old tree stands firm.", font(12, True), TEXT)
    fav_star(d, W - 44, 376, on=False)

    sticker_chip(d, 28, 420, "tree ★ 收藏", fill=PILL, pad_x=10, h=24, fsize=10, outline=LIME)
    sticker_chip(d, 140, 420, "看影视例句", fill=PILL, pad_x=10, h=24, fsize=10, outline=LAVENDER)

    # Sticky actions above animals
    rr(d, (16, 500, 186, 536), 14, PILL, CORAL, 1)
    txt(d, (101, 518), "老师停下", font(12, True), CORAL, anchor="mm")
    rr(d, (198, 500, W - 16, 536), 14, PILL, CYAN, 1)
    txt(d, (276, 518), "听示范句", font(12, True), CYAN, anchor="mm")
    rr(d, (16, 548, W - 16, 590), 16, MINT_BTN)
    txt(d, (W // 2, 569), "继续听下一段  →", font(14, True), "#102018", anchor="mm")
    return img


def frame_score() -> Image.Image:
    img = base_scene()
    img = soft_panel(img, (14, 150, W - 14, 620), radius=28, fill="#160E38", outline=LAVENDER, alpha=215)
    d = ImageDraw.Draw(img)
    img = paste_logo_overlay(img, (14, 40), 30)
    d = ImageDraw.Draw(img)
    txt(d, (W // 2, 172), "跟读打分", font(16, True), TEXT, anchor="mm")

    rr(d, (28, 200, W - 28, 270), 16, CARD, CYAN, 1)
    txt(d, (44, 214), "参考句（可收藏 ★）", font(10), MUTED)
    txt(d, (44, 236), "The old tree stands firm.", font(13, True), CYAN)
    fav_star(d, W - 48, 240, on=False)

    rr(d, (28, 290, W - 28, 342), 18, CORAL)
    txt(d, (W // 2, 316), "停止录音", font(14, True), "#FFFFFF", anchor="mm")

    d.ellipse((48, 370, 148, 470), outline=hex_rgb(LIME), width=8)
    txt(d, (98, 410), "92", font(28, True), TEXT, anchor="mm")
    txt(d, (98, 486), "匹配分", font(11), MUTED, anchor="mm")
    draw_star(d, 140, 380, r=7, fill=GOLD)

    words = "the old tree stands firm".split()
    x, y = 168, 380
    for i, wword in enumerate(words):
        col = "#5FCF6A" if i % 2 == 0 else "#4CB87A"
        tw = sticker_chip(d, x, y, wword, fill=col, pad_x=8, h=24, fsize=10, outline="#E8FFF0")
        x += tw + 6
        if x > W - 40:
            x = 168
            y += 30

    rr(d, (28, 520, W - 28, 570), 18, MINT_BTN)
    txt(d, (W // 2, 545), "完成并继续", font(14, True), "#102018", anchor="mm")
    return img


def frame_celebrate() -> Image.Image:
    img = base_scene()
    img = soft_panel(img, (28, 180, W - 28, 560), radius=32, fill="#160E38", outline=LIME, alpha=220)
    d = ImageDraw.Draw(img)
    img = paste_logo_overlay(img, (14, 40), 30)
    d = ImageDraw.Draw(img)

    for cx, cy, r in ((W // 2 - 70, 210, 9), (W // 2 + 72, 218, 8), (W // 2, 230, 6)):
        draw_star(d, cx, cy, r=r, fill=GOLD)

    txt(d, (W // 2, 280), "太棒了！", font(24, True), TEXT, anchor="mm")
    rr(d, (W // 2 - 48, 304, W // 2 + 48, 328), 12, "#1F3A28")
    txt(d, (W // 2, 316), "得分 92", font(13, True), LIME, anchor="mm")

    for i in range(3):
        draw_star(d, W // 2 - 64 + i * 64, 380, r=20, fill=GOLD)

    txt(d, (W // 2, 440), "That sounded natural — nice work!", font(12), MUTED, anchor="mm")
    sticker_chip(
        d, W // 2 - 70, 468, "★ Super star!", fill=LAVENDER, pad_x=14, h=28, fsize=12, outline="#FFFFFF"
    )

    rr(d, (56, 510, W - 56, 548), 18, MINT_BTN)
    txt(d, (W // 2, 529), "继续上课", font(15, True), "#102018", anchor="mm")
    return img


FRAMES = (
    ("00_styleboard", "00 伴学课程 · 清洁底图视觉板", frame_styleboard),
    ("01_lobby", "01 互动识词课 · 开课大厅", frame_lobby),
    ("02_teach", "02 讲解舞台 · 收藏（从这棵树说起）", frame_teach),
    ("03_score", "03 打分半屏", frame_score),
    ("04_celebrate", "04 得星鼓励弹窗", frame_celebrate),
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
                            "BG: exports/photo-tutor-course/bg_companion_clean.jpg\n"
                            "Clean plate — watermarks removed; 爱快英语 logo baked.\n"
                            "Overlay UI in mid sky; keep cat/dog visible.\n"
                            "Hook: 从这棵树说起 · Collect ★"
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
            "Background = cleaned user scenery (no redraw).",
            "Removed AI生成 + 千问; keep Acquire English art text; add 爱快英语 logo.",
            "Overlay UI only in empty mid sky.",
            "Collect ★ + short hook 从这棵树说起.",
            "Awaiting visual confirmation — no Flutter skin until approved.",
        ],
        "brief": "伴学课程 · 清洁底图 + UI 叠层",
        "primaryTheme": "companion-clean-bg-overlay",
        "atmosphereRef": "bg_companion_clean.jpg — cleaned user artwork, overlay chrome only",
    }
    PEN_PATH.write_text(json.dumps(doc, ensure_ascii=False, indent=2), encoding="utf-8")


def main() -> None:
    EXPORT.mkdir(parents=True, exist_ok=True)
    ensure_clean_bg()
    if USER_BG_SRC.exists() and not USER_BG_COPY.exists():
        Image.open(USER_BG_SRC).convert("RGB").save(USER_BG_COPY, quality=95)
    write_pen()
    readme = [
        "# 伴学课程 / 互动识词课 · 清洁底图确认稿",
        "",
        "**底图未重绘**：用户夜空插画，仅去水印并加上爱快英语 logo。",
        "",
        f"- 清洁底图：`{CLEAN_BG.resolve()}`",
        f"- 用户源副本：`{USER_BG_COPY.resolve()}`",
        "- 已去「AI生成」「千问」；保留底栏 Acquire English；左上 爱快英语 logo",
        "- 仅叠 UI（标题/卡片/按钮/收藏 ★）；钩子：从这棵树说起",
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
    print(f"BG {CLEAN_BG.resolve()}")


if __name__ == "__main__":
    main()
